import { readFile } from 'node:fs/promises'
import { homedir } from 'node:os'
import path from 'node:path'

import ssh2, {
  type AnyAuthMethod,
  type AuthHandlerMiddleware,
  type AuthenticationType,
  type BaseAgent,
  type ParsedKey,
} from 'ssh2'

// ssh2 CommonJS'tir; ESM ana süreçte yalnızca `Client` gibi bazı adlar named import olarak
// algılanır. `createAgent` ve `utils` için default import üzerinden erişilmelidir.
const { createAgent, utils } = ssh2

export const WINDOWS_OPENSSH_AGENT_PIPE = '\\\\.\\pipe\\openssh-ssh-agent'
export const DEFAULT_KEY_FILE_NAMES = ['id_ed25519', 'id_ecdsa', 'id_rsa'] as const

const AGENT_PROBE_TIMEOUT_MS = 3_000

export type NextAuth = (method: AnyAuthMethod | AuthenticationType | false) => void

// ssh2'nin tipleri `false` kabul etmez ancak çalışma zamanında "yöntem kalmadı" anlamına gelir.
export type PasswordlessAuthHandler = AuthHandlerMiddleware

export interface PasswordlessAuthDeps {
  env: NodeJS.ProcessEnv
  platform: NodeJS.Platform
  homeDir: () => string
  readFile: (filePath: string) => Promise<Buffer>
  parseKey: (data: Buffer) => ParsedKey | Error | Array<ParsedKey | Error>
  /** Ajan erişilebilir ve en az bir kimlik içeriyorsa ajanı, aksi halde null döndürür. */
  probeAgent: (agentPath: string) => Promise<BaseAgent | null>
}

/**
 * Denenecek SSH ajan yollarının sıralı listesi.
 * SSH_AUTH_SOCK varsa yalnız o; Windows'ta yoksa OpenSSH named pipe, ardından Pageant.
 */
export function resolveAgentPaths(env: NodeJS.ProcessEnv, platform: NodeJS.Platform): string[] {
  const socket = env.SSH_AUTH_SOCK?.trim()

  if (socket) {
    return [socket]
  }

  if (platform === 'win32') {
    return [WINDOWS_OPENSSH_AGENT_PIPE, 'pageant']
  }

  return []
}

function probeAgentDefault(agentPath: string): Promise<BaseAgent | null> {
  return new Promise((resolve) => {
    let settled = false
    const finish = (agent: BaseAgent | null) => {
      if (settled) {
        return
      }

      settled = true
      clearTimeout(timer)
      resolve(agent)
    }
    const timer = setTimeout(() => finish(null), AGENT_PROBE_TIMEOUT_MS)

    try {
      const agent = createAgent(agentPath)
      agent.getIdentities((error, keys) => {
        finish(!error && Array.isArray(keys) && keys.length > 0 ? agent : null)
      })
    } catch {
      finish(null)
    }
  })
}

const defaultDeps: PasswordlessAuthDeps = {
  env: process.env,
  platform: process.platform,
  homeDir: homedir,
  readFile: (filePath) => readFile(filePath),
  parseKey: (data) => utils.parseKey(data),
  probeAgent: probeAgentDefault,
}

/**
 * ~/.ssh altındaki şifresiz varsayılan anahtarları yükler.
 * Eksik, okunamayan, şifreli veya çözümlenemeyen anahtarlar atlanır.
 */
export async function loadDefaultPrivateKeys(
  deps: Pick<PasswordlessAuthDeps, 'homeDir' | 'readFile' | 'parseKey'>,
): Promise<ParsedKey[]> {
  const keys: ParsedKey[] = []
  let sshDir: string

  try {
    sshDir = path.join(deps.homeDir(), '.ssh')
  } catch {
    return keys
  }

  for (const fileName of DEFAULT_KEY_FILE_NAMES) {
    try {
      const content = await deps.readFile(path.join(sshDir, fileName))
      const parsed = deps.parseKey(content)
      const candidate = Array.isArray(parsed) ? parsed[0] : parsed

      if (!candidate || candidate instanceof Error || !candidate.isPrivateKey()) {
        continue
      }

      keys.push(candidate)
    } catch {
      continue
    }
  }

  return keys
}

/**
 * Parolasız bağlantı merdiveni: "none" -> SSH ajanı -> şifresiz varsayılan anahtarlar.
 * ssh2 `authHandler` imzasına uyar; her çağrıda `next` tam bir kez çağrılır.
 */
export function createPasswordlessAuthHandler(
  username: string,
  overrides: Partial<PasswordlessAuthDeps> = {},
): PasswordlessAuthHandler {
  const deps: PasswordlessAuthDeps = { ...defaultDeps, ...overrides }
  let stage: 'none' | 'agent' | 'keys' = 'none'
  let keyQueue: ParsedKey[] | null = null

  const run = async (methodsLeft: AuthenticationType[] | null, next: NextAuth) => {
    if (stage === 'none') {
      stage = 'agent'
      next({ type: 'none', username })
      return
    }

    // Sunucu publickey'i artık kabul etmiyorsa ajan/anahtar denemenin anlamı yok.
    if (methodsLeft && !methodsLeft.includes('publickey')) {
      next(false)
      return
    }

    if (stage === 'agent') {
      stage = 'keys'
      for (const agentPath of resolveAgentPaths(deps.env, deps.platform)) {
        const agent = await deps.probeAgent(agentPath)

        if (agent) {
          next({ type: 'agent', username, agent })
          return
        }
      }
    }

    if (keyQueue === null) {
      keyQueue = await loadDefaultPrivateKeys(deps)
    }

    const key = keyQueue.shift()

    if (key) {
      next({ type: 'publickey', username, key })
      return
    }

    next(false)
  }

  return (methodsLeft, _partialSuccess, nextAuth) => {
    const next = nextAuth as NextAuth
    run(methodsLeft as AuthenticationType[] | null, next).catch(() => next(false))
  }
}
