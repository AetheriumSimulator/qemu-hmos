/**
 * Batched serial console line buffer and LazyForEach IDataSource.
 * Strips ANSI escape sequences once on ingest, merges split chunks,
 * caps retained lines at maxLines with monotonic IDs, and coalesces UI flushes.
 */

export const ANSI_ESCAPE_REGEX: RegExp = /\x1b\[[0-9;]*m/g

export function stripAnsiCodes(text: string): string {
  return text.replace(ANSI_ESCAPE_REGEX, '')
}

export class ConsoleLine {
  readonly id: number
  text: string
  version: number

  constructor(id: number, text: string, version: number = 0) {
    this.id = id
    this.text = text
    this.version = version
  }

  key(): string {
    return this.version > 0 ? `${this.id}:${this.version}` : `${this.id}`
  }
}

export class ConsoleOutputDataSource implements IDataSource {
  private lines: ConsoleLine[] = []
  private listeners: DataChangeListener[] = []

  totalCount(): number {
    return this.lines.length
  }

  getData(index: number): ConsoleLine {
    return this.lines[index]
  }

  getLines(): ConsoleLine[] {
    return this.lines
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener)
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index = this.listeners.indexOf(listener)
    if (index >= 0) {
      this.listeners.splice(index, 1)
    }
  }

  replaceAll(nextLines: ConsoleLine[]): void {
    this.lines = nextLines
    this.notifyReloaded()
  }

  private notifyReloaded(): void {
    for (const listener of this.listeners) {
      listener.onDataReloaded()
    }
  }
}

interface PendingOp {
  isDiscreteLine: boolean
  text: string
}

export class ConsoleOutputController {
  readonly dataSource: ConsoleOutputDataSource = new ConsoleOutputDataSource()
  private readonly maxLines: number
  private readonly flushIntervalMs: number
  private readonly onFlushed: () => void
  private lines: ConsoleLine[] = []
  private pendingOps: PendingOp[] = []
  private nextId: number = 1
  private hasOpenLine: boolean = false
  private flushTimer: number = -1
  private active: boolean = true

  constructor(maxLines: number = 1000, flushIntervalMs: number = 16, onFlushed: () => void = (): void => {}) {
    this.maxLines = maxLines
    this.flushIntervalMs = flushIntervalMs
    this.onFlushed = onFlushed
  }

  isActive(): boolean {
    return this.active
  }

  appendLine(text: string): void {
    if (!this.active) return
    this.pendingOps.push({ isDiscreteLine: true, text: stripAnsiCodes(text) })
    this.scheduleFlush()
  }

  appendChunk(chunk: string): void {
    if (!this.active || chunk.length === 0) return
    this.pendingOps.push({ isDiscreteLine: false, text: stripAnsiCodes(chunk) })
    this.scheduleFlush()
  }

  private scheduleFlush(): void {
    if (this.flushTimer !== -1) return
    this.flushTimer = setTimeout((): void => {
      this.flushTimer = -1
      this.flushNow()
    }, this.flushIntervalMs)
  }

  flushNow(): boolean {
    if (this.flushTimer !== -1) {
      clearTimeout(this.flushTimer)
      this.flushTimer = -1
    }
    if (!this.active || this.pendingOps.length === 0) {
      return false
    }

    const ops = this.pendingOps
    this.pendingOps = []

    for (const op of ops) {
      if (op.isDiscreteLine) {
        this.hasOpenLine = false
        const parts = op.text.split('\n')
        for (const part of parts) {
          this.pushNewLine(this.trimCarriageReturn(part))
        }
      } else {
        this.applyChunk(op.text)
      }
    }

    if (this.lines.length > this.maxLines) {
      this.lines = this.lines.slice(-this.maxLines)
    }

    this.dataSource.replaceAll(this.lines.slice())
    this.onFlushed()
    return true
  }

  clear(): void {
    if (this.flushTimer !== -1) {
      clearTimeout(this.flushTimer)
      this.flushTimer = -1
    }
    this.pendingOps = []
    this.lines = []
    this.hasOpenLine = false
    this.dataSource.replaceAll([])
  }

  deactivate(): void {
    this.active = false
    if (this.flushTimer !== -1) {
      clearTimeout(this.flushTimer)
      this.flushTimer = -1
    }
    this.pendingOps = []
  }

  private applyChunk(cleaned: string): void {
    const parts = cleaned.split('\n')
    const lastIndex = parts.length - 1

    for (let i = 0; i < parts.length; i++) {
      const segment = this.trimCarriageReturn(parts[i])
      const isLast = i === lastIndex

      if (i === 0 && this.hasOpenLine && this.lines.length > 0) {
        const current = this.lines[this.lines.length - 1]
        if (segment.length > 0) {
          current.text += segment
          current.version++
        }
        if (!isLast) {
          this.hasOpenLine = false
        }
      } else if (isLast) {
        if (segment.length > 0) {
          this.pushNewLine(segment)
          this.hasOpenLine = true
        } else {
          this.hasOpenLine = false
        }
      } else {
        this.pushNewLine(segment)
        this.hasOpenLine = false
      }
    }
  }

  private pushNewLine(text: string): void {
    this.lines.push(new ConsoleLine(this.nextId++, text))
  }

  private trimCarriageReturn(text: string): string {
    return text.endsWith('\r') ? text.slice(0, -1) : text
  }
}
