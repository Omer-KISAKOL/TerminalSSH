import { MAX_PORT, MIN_PORT } from '@shared/constants/validation'

export const DEFAULT_SSH_PORT = 22

export interface ParsedSshTarget {
  /** Boş olabilir (ör. `ssh ornek-sunucu`). */
  username: string
  host: string
  /** Girdide port belirtilmediyse null (çağıran taraf varsayılan 22'yi korur). */
  port: number | null
}

// Değer alan ssh bayrakları (değeri hedef sanılmasın diye atlanır).
const FLAGS_WITH_VALUE = new Set([
  'B',
  'b',
  'c',
  'D',
  'E',
  'e',
  'F',
  'I',
  'i',
  'J',
  'L',
  'm',
  'O',
  'o',
  'Q',
  'R',
  'S',
  'W',
  'w',
])

function parsePort(text: string): number | null {
  if (!/^\d+$/.test(text)) {
    return null
  }

  const port = Number.parseInt(text, 10)
  return port >= MIN_PORT && port <= MAX_PORT ? port : null
}

type HostPort = { host: string; port: number | null }

function splitHostAndPort(value: string): HostPort | null {
  if (value.length === 0) {
    return null
  }

  if (value.startsWith('[')) {
    const end = value.indexOf(']')

    if (end <= 1) {
      return null
    }

    const host = value.slice(1, end)
    const rest = value.slice(end + 1)

    if (rest.length === 0) {
      return { host, port: null }
    }

    if (!rest.startsWith(':')) {
      return null
    }

    const port = parsePort(rest.slice(1))
    return port === null ? null : { host, port }
  }

  const colonCount = value.split(':').length - 1

  // Birden fazla ':' ve köşeli parantez yok -> ham IPv6 adresi, port yok.
  if (colonCount > 1) {
    return { host: value, port: null }
  }

  if (colonCount === 1) {
    const [host, portText] = value.split(':') as [string, string]
    const port = parsePort(portText)

    if (!host || port === null) {
      return null
    }

    return { host, port }
  }

  return { host: value, port: null }
}

function parseDestination(destination: string): { username: string; hp: HostPort } | null {
  const at = destination.lastIndexOf('@')
  const username = at >= 0 ? destination.slice(0, at) : ''
  const hostPart = at >= 0 ? destination.slice(at + 1) : destination
  const hp = splitHostAndPort(hostPart)

  if (!hp || /[\s/\\]/.test(hp.host) || /\s/.test(username)) {
    return null
  }

  return { username, hp }
}

/**
 * Yapıştırılan/yazılan bir SSH hedefini ayrıştırır. Saf fonksiyondur.
 *
 * Desteklenen örnekler:
 *   `ssh root@ornek-sunucu`, `root@ornek-sunucu`, `ssh -p 2222 root@host`, `ssh root@host -p 2222`,
 *   `ssh -l root host`, `root@host:2222`, `root@192.168.1.10`, `root@[::1]:2222`,
 *   `ssh://root@host:2222`
 *
 * Geçersiz / anlaşılamayan girdide null döner.
 */
export function parseSshTarget(input: string): ParsedSshTarget | null {
  let text = input.trim()

  if (text.length === 0) {
    return null
  }

  if (/^ssh:\/\//i.test(text)) {
    text = text.slice('ssh://'.length).replace(/\/+$/, '')
  }

  const tokens = text.split(/\s+/)

  if (tokens[0]?.toLowerCase() === 'ssh') {
    tokens.shift()
  }

  let flagPort: number | null = null
  let flagUser: string | null = null
  let destination: string | null = null

  for (let index = 0; index < tokens.length; index += 1) {
    const token = tokens[index] as string

    if (destination !== null) {
      // Hedeften sonra yalnızca ssh bayrakları (ör. `-p 2222`) anlamlıdır; uzak komut yok sayılır.
      if (!token.startsWith('-')) {
        break
      }
    }

    if (token.startsWith('-') && token.length > 1) {
      const flag = token[1] as string
      const inline = token.slice(2)

      if (flag === 'p' || flag === 'l' || FLAGS_WITH_VALUE.has(flag)) {
        const value = inline.length > 0 ? inline : tokens[(index += 1)]

        if (value === undefined) {
          return null
        }

        if (flag === 'p') {
          const port = parsePort(value)

          if (port === null) {
            return null
          }

          flagPort = port
        } else if (flag === 'l') {
          flagUser = value
        }
      }

      continue
    }

    destination = token
  }

  if (destination === null) {
    return null
  }

  const parsed = parseDestination(destination)

  if (!parsed) {
    return null
  }

  return {
    username: parsed.username || flagUser || '',
    host: parsed.hp.host,
    port: parsed.hp.port ?? flagPort,
  }
}

/**
 * Host alanına yapıştırılan metnin "kullanıcı@sunucu" biçiminde olup olmadığını
 * (yani formu doldurmaya değer olup olmadığını) söyler.
 */
export function parseSshTargetWithUser(
  input: string,
): (ParsedSshTarget & { username: string }) | null {
  const parsed = parseSshTarget(input)
  return parsed && parsed.username.length > 0 ? parsed : null
}

export function formatSshTargetLabel(target: Pick<ParsedSshTarget, 'username' | 'host'>): string {
  return `${target.username}@${target.host}`
}
