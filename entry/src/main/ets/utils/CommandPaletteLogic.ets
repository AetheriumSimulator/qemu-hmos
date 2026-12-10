/**
 * Pure ArkTS state & logic helpers for CommandPalette keyboard navigation,
 * selection bounds, error validation, and modal focus-trigger restoration.
 *
 * Kept free of @ohos/@kit UI imports so it can be unit-tested directly
 * under @ohos/hypium without requiring an ArkUI runtime.
 */

export interface VMInfo {
  id: string
  name: string
  status: string  // running | stopped | paused
  osType: string  // Windows | Linux
}

// HarmonyOS @kit.InputKit KeyCode values for keyboard navigation & shortcuts
export class CommandPaletteKeyCodes {
  static readonly DPAD_UP: number = 2012
  static readonly DPAD_DOWN: number = 2013
  static readonly KEY_C: number = 2019
  static readonly TAB: number = 2049
  static readonly SPACE: number = 2050
  static readonly ENTER: number = 2054
  static readonly DEL: number = 2055
  static readonly ESCAPE: number = 2070
}

export type PaletteKeyAction =
  'move_up' | 'move_down' | 'close' | 'backspace_exit' | 'trap_tab' | 'none'

export interface CommandValidationResult {
  valid: boolean
  vm?: VMInfo
  command?: string
  errorMessage: string
}

export function findVmByName(vmList: VMInfo[], name: string): VMInfo | undefined {
  if (!name) {
    return undefined
  }
  const lowerName = name.toLowerCase()
  return vmList.find((vm: VMInfo): boolean =>
    vm.name.toLowerCase() === lowerName ||
    vm.name.toLowerCase().includes(lowerName)
  )
}

export function clampSelectionIndex(currentIndex: number, delta: number, resultCount: number): number {
  if (resultCount <= 0) {
    return 0
  }
  const newIndex = currentIndex + delta
  if (newIndex < 0) {
    return 0
  }
  if (newIndex >= resultCount) {
    return resultCount - 1
  }
  return newIndex
}

export function computeSelectionScrollOffset(
  selectedIndex: number,
  currentScrollY: number,
  viewportHeight: number,
  rowHeight: number = 56,
  paddingTop: number = 8
): number | null {
  if (selectedIndex < 0 || viewportHeight <= 0) {
    return null
  }
  const itemTop = paddingTop + selectedIndex * rowHeight
  const itemBottom = itemTop + rowHeight
  if (itemTop < currentScrollY) {
    return Math.max(0, itemTop - paddingTop)
  }
  if (itemBottom > currentScrollY + viewportHeight) {
    return Math.max(0, itemBottom - viewportHeight + paddingTop)
  }
  return null
}

export function canExitCommandModeOnBackspace(
  isCommandMode: boolean,
  displayText: string,
  isTransitioning: boolean
): boolean {
  return isCommandMode && displayText === '' && !isTransitioning
}

export function resolvePaletteKeyAction(
  isKeyDown: boolean,
  keyCode: number,
  isCommandMode: boolean,
  displayText: string,
  isTransitioning: boolean
): PaletteKeyAction {
  if (!isKeyDown) {
    return 'none'
  }
  if (keyCode === CommandPaletteKeyCodes.DPAD_UP) {
    return 'move_up'
  }
  if (keyCode === CommandPaletteKeyCodes.DPAD_DOWN) {
    return 'move_down'
  }
  if (keyCode === CommandPaletteKeyCodes.ESCAPE) {
    return 'close'
  }
  if (keyCode === CommandPaletteKeyCodes.TAB) {
    return 'trap_tab'
  }
  if (keyCode === CommandPaletteKeyCodes.DEL &&
    canExitCommandModeOnBackspace(isCommandMode, displayText, isTransitioning)) {
    return 'backspace_exit'
  }
  return 'none'
}

export function validateVmTargetCommand(vmList: VMInfo[], args: string[]): CommandValidationResult {
  const vmName = args.join(' ')
  const vm = findVmByName(vmList, vmName)
  if (!vm && vmName) {
    return {
      valid: false,
      errorMessage: `找不到虚拟机: ${vmName}`
    }
  }
  return {
    valid: true,
    vm: vm,
    errorMessage: ''
  }
}

export function validateVmRunCommand(vmList: VMInfo[], args: string[]): CommandValidationResult {
  if (args.length < 2) {
    return {
      valid: false,
      errorMessage: '用法: /vm.run <虚拟机名> <命令>'
    }
  }
  const vmName = args[0]
  const command = args.slice(1).join(' ')
  const vm = findVmByName(vmList, vmName)
  if (!vm) {
    return {
      valid: false,
      errorMessage: `找不到虚拟机: ${vmName}`
    }
  }
  if (vm.status !== 'running') {
    return {
      valid: false,
      errorMessage: `虚拟机 ${vmName} 未运行`
    }
  }
  return {
    valid: true,
    vm: vm,
    command: command,
    errorMessage: ''
  }
}

export class CommandPaletteFocusTracker {
  private triggerId: string = ''
  private restoreSuppressed: boolean = false

  open(triggerId: string): void {
    this.triggerId = triggerId
    this.restoreSuppressed = false
  }

  suppressRestore(): void {
    this.restoreSuppressed = true
    this.triggerId = ''
  }

  getTriggerId(): string {
    return this.triggerId
  }

  isRestoreSuppressed(): boolean {
    return this.restoreSuppressed
  }

  consumeRestoreTarget(restoreRequested: boolean): string {
    const target = (restoreRequested && !this.restoreSuppressed) ? this.triggerId : ''
    this.triggerId = ''
    this.restoreSuppressed = false
    return target
  }
}
