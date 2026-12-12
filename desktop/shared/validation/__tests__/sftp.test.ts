import { describe, expect, it } from 'vitest'

import { assertSftpConnectRequest } from '../sftp'
import { IpcValidationError } from '../ssh'

describe('assertSftpConnectRequest', () => {
  const base = { host: 'tso-app', port: 22, username: 'root', authType: 'password' as const }

  it('parolasız parola kimlik doğrulamasını kabul eder', () => {
    expect(assertSftpConnectRequest(base)).toMatchObject({ host: 'tso-app', password: undefined })
  })

  it('özel anahtar yolunu hâlâ zorunlu tutar', () => {
    expect(() => assertSftpConnectRequest({ ...base, authType: 'privateKey' })).toThrow(
      IpcValidationError,
    )
  })
})
