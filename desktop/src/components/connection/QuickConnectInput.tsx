import { useId, useState } from 'react'

import { useLocale } from '@/hooks/useLocale'
import { parseSshTargetWithUser, type ParsedSshTarget } from '@/lib/parse-ssh-target'

export type QuickConnectTarget = ParsedSshTarget

type QuickConnectInputProps = {
  disabled?: boolean
  compact?: boolean
  onQuickConnect: (target: QuickConnectTarget) => void
}

export function QuickConnectInput({
  disabled = false,
  compact = false,
  onQuickConnect,
}: QuickConnectInputProps) {
  const { t } = useLocale()
  const inputId = useId()
  const [value, setValue] = useState('')
  const [invalid, setInvalid] = useState(false)

  const submit = () => {
    if (value.trim().length === 0) {
      return
    }

    const target = parseSshTargetWithUser(value)

    if (!target) {
      setInvalid(true)
      return
    }

    setInvalid(false)
    setValue('')
    onQuickConnect(target)
  }

  return (
    <div>
      <label
        htmlFor={inputId}
        className={`mb-1.5 block font-medium text-text ${compact ? 'text-xs uppercase tracking-wide text-text-muted' : 'text-sm'}`}
      >
        {t('quickConnect.label')}
      </label>
      <input
        id={inputId}
        type="text"
        autoComplete="off"
        spellCheck={false}
        disabled={disabled}
        value={value}
        placeholder={t('quickConnect.placeholder')}
        aria-invalid={invalid}
        aria-describedby={`${inputId}-hint`}
        className="field-input font-mono"
        onChange={(event) => {
          setValue(event.target.value)
          setInvalid(false)
        }}
        onKeyDown={(event) => {
          if (event.key === 'Enter' && !event.nativeEvent.isComposing) {
            event.preventDefault()
            submit()
          }
        }}
      />
      <p
        id={`${inputId}-hint`}
        className={`mt-1 text-xs ${invalid ? 'text-status-error' : 'text-text-muted'}`}
        role={invalid ? 'alert' : undefined}
      >
        {invalid ? t('quickConnect.invalid') : t('quickConnect.hint')}
      </p>
    </div>
  )
}
