import { describe, expect, it } from 'vitest'

import { MAX_PORT, MIN_PORT } from '@shared/constants/validation'

import { DEFAULT_CONNECTION_FORM, validateConnectionForm } from '../connection-form'

describe('validateConnectionForm', () => {
  it('yeni bağlantıda sunucu ve parola kaydını açık tutar', () => {
    expect(DEFAULT_CONNECTION_FORM.saveProfile).toBe(true)
    expect(DEFAULT_CONNECTION_FORM.savePassword).toBe(true)
  })

  it('geçerli parola bağlantısını kabul eder', () => {
    expect(
      validateConnectionForm({
        ...DEFAULT_CONNECTION_FORM,
        name: 'sunucu',
        host: 'example.com',
        port: '22',
        username: 'user',
        password: 'secret',
      }),
    ).toBeNull()
  })

  it('parolasız bağlantıyı kabul eder (parola boş, parolayı kaydet açık)', () => {
    const values = {
      ...DEFAULT_CONNECTION_FORM,
      name: 'sunucu',
      host: 'ornek-sunucu',
      username: 'root',
      password: '',
    }

    expect(values.savePassword).toBe(true)
    expect(validateConnectionForm(values)).toBeNull()
    expect(validateConnectionForm({ ...values, savePassword: false })).toBeNull()
  })

  it('özel anahtar yolunu hâlâ zorunlu tutar', () => {
    expect(
      validateConnectionForm({
        ...DEFAULT_CONNECTION_FORM,
        name: 'sunucu',
        host: 'example.com',
        username: 'user',
        authType: 'privateKey',
      }),
    ).toBe('Özel anahtar dosyası seçilmeli.')
  })

  it('port sınırlarını doğrular', () => {
    expect(
      validateConnectionForm({
        ...DEFAULT_CONNECTION_FORM,
        name: 'sunucu',
        host: 'example.com',
        port: String(MIN_PORT - 1),
        username: 'user',
        password: 'secret',
      }),
    ).toContain(String(MIN_PORT))

    expect(
      validateConnectionForm({
        ...DEFAULT_CONNECTION_FORM,
        name: 'sunucu',
        host: 'example.com',
        port: String(MAX_PORT + 1),
        username: 'user',
        password: 'secret',
      }),
    ).toContain(String(MAX_PORT))
  })

  it('sayısal olmayan portu reddeder', () => {
    expect(
      validateConnectionForm({
        ...DEFAULT_CONNECTION_FORM,
        name: 'sunucu',
        host: 'example.com',
        port: 'abc',
        username: 'user',
        password: 'secret',
      }),
    ).toBe('Port geçerli bir sayı olmalı.')
  })
})
