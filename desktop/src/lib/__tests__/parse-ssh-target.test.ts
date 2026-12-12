import { describe, expect, it } from 'vitest'

import { parseSshTarget, parseSshTargetWithUser } from '../parse-ssh-target'

describe('parseSshTarget', () => {
  it.each([
    ['ssh root@tso-app', { username: 'root', host: 'tso-app', port: null }],
    ['root@tso-app', { username: 'root', host: 'tso-app', port: null }],
    ['  SSH   root@tso-app  ', { username: 'root', host: 'tso-app', port: null }],
    ['ssh -p 2222 root@host', { username: 'root', host: 'host', port: 2222 }],
    ['ssh -p2222 root@host', { username: 'root', host: 'host', port: 2222 }],
    ['ssh root@host -p 2222', { username: 'root', host: 'host', port: 2222 }],
    ['root@host:2222', { username: 'root', host: 'host', port: 2222 }],
    ['root@192.168.1.10', { username: 'root', host: '192.168.1.10', port: null }],
    ['ssh root@192.168.1.10:2200', { username: 'root', host: '192.168.1.10', port: 2200 }],
    ['root@[::1]:2222', { username: 'root', host: '::1', port: 2222 }],
    ['root@[fe80::1]', { username: 'root', host: 'fe80::1', port: null }],
    ['root@fe80::1', { username: 'root', host: 'fe80::1', port: null }],
    ['ssh -l root host', { username: 'root', host: 'host', port: null }],
    ['ssh://root@host:2022', { username: 'root', host: 'host', port: 2022 }],
    [
      'ssh -i ~/.ssh/key -o StrictHostKeyChecking=no root@host',
      { username: 'root', host: 'host', port: null },
    ],
    ['ssh root@host uptime', { username: 'root', host: 'host', port: null }],
    ['ssh tso-app', { username: '', host: 'tso-app', port: null }],
    ['user@domain.com@host', { username: 'user@domain.com', host: 'host', port: null }],
  ])('%s', (input, expected) => {
    expect(parseSshTarget(input)).toEqual(expected)
  })

  it('port belirtilmezse null döner (varsayılan 22 çağıranda kalır)', () => {
    expect(parseSshTarget('root@tso-app')?.port).toBeNull()
  })

  it.each([
    '',
    '   ',
    'ssh',
    'root@',
    'root@host:abc',
    'root@host:0',
    'root@host:70000',
    'ssh -p abc root@host',
    'ssh -p',
    'root@[::1',
    'root@[]:22',
  ])('geçersiz girdi reddedilir: %j', (input) => {
    expect(parseSshTarget(input)).toBeNull()
  })

  it('kullanıcı adı boş olabilir ama host zorunludur', () => {
    expect(parseSshTarget('@host')).toEqual({ username: '', host: 'host', port: null })
  })
})

describe('parseSshTargetWithUser', () => {
  it('kullanıcı adı içeren hedefleri döndürür', () => {
    expect(parseSshTargetWithUser('ssh root@tso-app')).toEqual({
      username: 'root',
      host: 'tso-app',
      port: null,
    })
  })

  it('kullanıcı adı yoksa null döner', () => {
    expect(parseSshTargetWithUser('tso-app')).toBeNull()
    expect(parseSshTargetWithUser('ssh tso-app')).toBeNull()
  })
})
