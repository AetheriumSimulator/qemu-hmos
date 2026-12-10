import { accessibility } from '@kit.AccessibilityKit'
import hilog from '@ohos.hilog'

export type AnnouncementPriority = 'polite' | 'assertive'

export interface AnnouncementOptions {
  priority?: AnnouncementPriority
  throttleKey?: string
  throttleMs?: number
  dedupeWindowMs?: number
}

export type AccessibilityEventSender = (text: string) => void
export type ClockProvider = () => number

const APP_BUNDLE_NAME: string = 'com.caidingding233.qemuhmos'
const DEFAULT_DEDUPE_WINDOW_MS: number = 1500
const DEFAULT_THROTTLE_MS: number = 1000

/**
 * Strip decorative emoji prefixes/symbols and normalize whitespace so
 * HarmonyOS ScreenReader speaks concise, clear status messages.
 */
export function stripDecorativeEmojis(text: string): string {
  if (!text) {
    return ''
  }
  return text
    .replace(/[✅❌🔗🔧🗑️⚠️ℹ️⌨️⌨🎤🔇🟢🔴🟡⏳📥📦💾🖥️💻🚀✨🎉]/g, '')
    .replace(/\uFE0F/g, '')
    .replace(/\s+/g, ' ')
    .trim()
}

function defaultSendAnnouncement(text: string): void {
  try {
    const eventInfo = new accessibility.EventInfo({
      type: 'announceForAccessibility',
      bundleName: APP_BUNDLE_NAME,
      triggerAction: 'common',
      textAnnouncedForAccessibility: text
    })
    accessibility.sendAccessibilityEvent(eventInfo).catch((err: Error) => {
      hilog.debug(0x0000, 'A11Y_ANNOUNCER', 'sendAccessibilityEvent rejected: %{public}s', err.message)
    })
  } catch (e) {
    hilog.debug(0x0000, 'A11Y_ANNOUNCER', 'sendAccessibilityEvent unavailable: %{public}s', (e as Error).message)
  }
}

export class AccessibilityAnnouncer {
  private static instance: AccessibilityAnnouncer | null = null

  private readonly sender: AccessibilityEventSender
  private readonly now: ClockProvider
  private lastMessage: string = ''
  private lastMessageTs: number = -1
  private throttleTimestamps: Map<string, number> = new Map()

  constructor(
    sender: AccessibilityEventSender = defaultSendAnnouncement,
    clock: ClockProvider = (): number => Date.now()
  ) {
    this.sender = sender
    this.now = clock
  }

  public static getInstance(): AccessibilityAnnouncer {
    if (!AccessibilityAnnouncer.instance) {
      AccessibilityAnnouncer.instance = new AccessibilityAnnouncer()
    }
    return AccessibilityAnnouncer.instance
  }

  /**
   * Announce a live status or alert message without shifting focus.
   * Returns true if an announcement was dispatched, false if suppressed
   * by emptiness, deduplication, or throttling.
   */
  public announce(rawMessage: string, options?: AnnouncementOptions): boolean {
    const message = stripDecorativeEmojis(rawMessage)
    if (message.length === 0) {
      return false
    }

    const priority: AnnouncementPriority = options?.priority ?? 'polite'
    const currentTs = this.now()
    const dedupeWindowMs = options?.dedupeWindowMs ?? DEFAULT_DEDUPE_WINDOW_MS

    if (
      priority !== 'assertive' &&
      this.lastMessage === message &&
      this.lastMessageTs >= 0 &&
      (currentTs - this.lastMessageTs) < dedupeWindowMs
    ) {
      return false
    }

    const throttleKey = options?.throttleKey
    if (priority !== 'assertive' && throttleKey && throttleKey.length > 0) {
      const throttleMs = options?.throttleMs ?? DEFAULT_THROTTLE_MS
      const lastKeyTs = this.throttleTimestamps.get(throttleKey)
      if (lastKeyTs !== undefined && (currentTs - lastKeyTs) < throttleMs) {
        return false
      }
      this.throttleTimestamps.set(throttleKey, currentTs)
    }

    this.lastMessage = message
    this.lastMessageTs = currentTs

    try {
      this.sender(message)
      return true
    } catch (e) {
      hilog.debug(0x0000, 'A11Y_ANNOUNCER', 'announce sender failed: %{public}s', (e as Error).message)
      return false
    }
  }

  public announcePolite(message: string, throttleKey?: string, throttleMs?: number): boolean {
    return this.announce(message, {
      priority: 'polite',
      throttleKey: throttleKey,
      throttleMs: throttleMs
    })
  }

  public announceAssertive(message: string): boolean {
    return this.announce(message, {
      priority: 'assertive'
    })
  }

  public reset(): void {
    this.lastMessage = ''
    this.lastMessageTs = -1
    this.throttleTimestamps.clear()
  }
}
