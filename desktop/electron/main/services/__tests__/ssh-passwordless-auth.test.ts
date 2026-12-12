import path from 'node:path'

import type { AnyAuthMethod, BaseAgent, ParsedKey } from 'ssh2'
import { describe, expect, it, vi } from 'vitest'

import {
  WINDOWS_OPENSSH_AGENT_PIPE,
  createPasswordlessAuthHandler,
  loadDefaultPrivateKeys,
  resolveAgentPaths,
  type PasswordlessAuthDeps,
} from '../ssh-passwordless-auth'

const fakeKey = (name: string) => ({ name, isPrivateKey: () => true }) as unknown as ParsedKey
const fakeAgent = {} as BaseAgent

function makeDeps(overrides: Partial<PasswordlessAuthDeps> = {}): PasswordlessAuthDeps {
  return {
    env: {},
    platform: 'linux',
    homeDir: () => '/home/u',
    readFile: vi.fn().mockRejectedValue(Object.assign(new Error('nope'), { code: 'ENOENT' })),
    parseKey: vi.fn(),
    probeAgent: vi.fn().mockResolvedValue(null),
    ...overrides,
  }
}

/** Merdiveni bitene kadar çalıştırır ve sırayla seçilen yöntemleri döndürür. */
async function drive(
  handler: ReturnType<typeof createPasswordlessAuthHandler>,
  methodsLeft: Array<'publickey' | 'password' | 'keyboard-interactive'> = ['publickey', 'password'],
): Promise<Array<AnyAuthMethod | false | string>> {
  const attempts: Array<AnyAuthMethod | false | string> = []

  for (let index = 0; index < 10; index += 1) {
    const attempt = await new Promise<AnyAuthMethod | false | string>((resolve) => {
      handler((index === 0 ? null : methodsLeft) as never, false, resolve as never)
    })
    attempts.push(attempt)

    if (attempt === false) {
      break
    }
  }

  return attempts
}

describe('resolveAgentPaths', () => {
  it('SSH_AUTH_SOCK varsa yalnız onu kullanır', () => {
    expect(resolveAgentPaths({ SSH_AUTH_SOCK: '/run/agent.sock' }, 'linux')).toEqual([
      '/run/agent.sock',
    ])
    expect(resolveAgentPaths({ SSH_AUTH_SOCK: '/tmp/a' }, 'win32')).toEqual(['/tmp/a'])
  })

  it('SSH_AUTH_SOCK yoksa yalnız Windows için openssh pipe ve pageant döner', () => {
    expect(resolveAgentPaths({}, 'win32')).toEqual([WINDOWS_OPENSSH_AGENT_PIPE, 'pageant'])
    expect(resolveAgentPaths({}, 'linux')).toEqual([])
    expect(resolveAgentPaths({}, 'darwin')).toEqual([])
  })
})

describe('loadDefaultPrivateKeys', () => {
  it('eksik, şifreli ve okunamayan anahtarları atlar; sırayı korur', async () => {
    const files: Record<string, string> = {
      [path.join('/home/u/.ssh', 'id_ed25519')]: 'enc',
      [path.join('/home/u/.ssh', 'id_rsa')]: 'ok',
    }
    const deps = makeDeps({
      readFile: vi.fn(async (file: string) => {
        if (file in files) {
          return Buffer.from(files[file] as string)
        }
        throw Object.assign(new Error('missing'), { code: 'ENOENT' })
      }),
      parseKey: vi.fn((data: Buffer) =>
        data.toString() === 'enc' ? new Error('Encrypted private OpenSSH key') : fakeKey('rsa'),
      ),
    })

    const keys = await loadDefaultPrivateKeys(deps)

    expect(keys).toHaveLength(1)
    expect((keys[0] as unknown as { name: string }).name).toBe('rsa')
  })
})

describe('createPasswordlessAuthHandler', () => {
  it('önce none dener', async () => {
    const attempts = await drive(createPasswordlessAuthHandler('root', makeDeps()))

    expect(attempts[0]).toEqual({ type: 'none', username: 'root' })
  })

  it('none başarısız olunca ajanı, ardından anahtarları dener', async () => {
    const deps = makeDeps({
      env: { SSH_AUTH_SOCK: '/run/agent.sock' },
      probeAgent: vi.fn().mockResolvedValue(fakeAgent),
      readFile: vi.fn().mockResolvedValue(Buffer.from('k')),
      parseKey: vi.fn(() => fakeKey('k')),
    })

    const attempts = await drive(createPasswordlessAuthHandler('root', deps))

    expect(attempts[0]).toEqual({ type: 'none', username: 'root' })
    expect(attempts[1]).toEqual({ type: 'agent', username: 'root', agent: fakeAgent })
    // id_ed25519, id_ecdsa, id_rsa sırasıyla
    expect(attempts.slice(2, 5).map((a) => (a as { type: string }).type)).toEqual([
      'publickey',
      'publickey',
      'publickey',
    ])
    expect(attempts[5]).toBe(false)
    expect(deps.probeAgent).toHaveBeenCalledWith('/run/agent.sock')
  })

  it('ajan yoksa doğrudan anahtarlara geçer; hiçbiri yoksa false döner', async () => {
    const attempts = await drive(createPasswordlessAuthHandler('root', makeDeps()))

    expect(attempts).toEqual([{ type: 'none', username: 'root' }, false])
  })

  it('Windows: openssh pipe boşsa pageant ajanını dener', async () => {
    const probeAgent = vi.fn(async (agentPath: string) =>
      agentPath === 'pageant' ? fakeAgent : null,
    )
    const deps = makeDeps({ platform: 'win32', probeAgent })

    const attempts = await drive(createPasswordlessAuthHandler('root', deps))

    expect(attempts[1]).toEqual({ type: 'agent', username: 'root', agent: fakeAgent })
    expect(probeAgent.mock.calls.map(([agentPath]) => agentPath)).toEqual([
      WINDOWS_OPENSSH_AGENT_PIPE,
      'pageant',
    ])
  })

  it('sunucu publickey sunmuyorsa ajan/anahtar denemez', async () => {
    const deps = makeDeps({
      env: { SSH_AUTH_SOCK: '/run/agent.sock' },
      probeAgent: vi.fn().mockResolvedValue(fakeAgent),
    })

    const attempts = await drive(createPasswordlessAuthHandler('root', deps), ['password'])

    expect(attempts).toEqual([{ type: 'none', username: 'root' }, false])
    expect(deps.probeAgent).not.toHaveBeenCalled()
  })
})
