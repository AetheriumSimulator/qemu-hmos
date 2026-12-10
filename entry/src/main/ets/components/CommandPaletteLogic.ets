/**
 * Pure, deterministic state and command evaluation helpers for CommandPalette.
 *
 * Extracted so both `@ohos/hypium` unit tests (`entry/src/test/CommandPalette.test.ets`)
 * and headless CI tests can verify selection bounds, Escape dismissal, Backspace
 * command-mode exit, all 7 command error paths, and focus-trigger restoration tracking.
 */

export interface PaletteVmSummary {
  id: string
  name: string
  status: string
  osType: string
}

export interface CommandEvaluationResult {
  handled: boolean
  shouldClose: boolean
  errorMessage: string
  action?: 'start' | 'stop' | 'vnc' | 'console' | 'run'
  vmId?: string
  vmName?: string
  command?: string
}

export interface PaletteFocusRestoreState {
  triggerId: string
  suppressRestore: boolean
}

/**
 * Clamps selection index movement safely; returns 0 when results are empty.
 */
export function computeNextSelectionIndex(
  currentIndex: number,
  delta: number,
  resultCount: number
): number {
  if (resultCount <= 0) {
    return 0
  }
  const clampedCurrent = Math.max(0, Math.min(resultCount - 1, currentIndex))
  const candidate = clampedCurrent + delta
  if (candidate < 0) {
    return 0
  }
  if (candidate >= resultCount) {
    return resultCount - 1
  }
  return candidate
}

/**
 * Determines whether Backspace should exit command mode.
 * Guarded against rapid key presses while a mode transition animation is active.
 */
export function shouldExitCommandModeOnBackspace(
  isCommandMode: boolean,
  displayText: string,
  isTransitioning: boolean
): boolean {
  return isCommandMode && displayText === '' && !isTransitioning
}

/**
 * Finds a VM by exact or substring case-insensitive name match.
 */
export function findVmByNameInList(
  vmList: PaletteVmSummary[],
  name: string
): PaletteVmSummary | undefined {
  if (!name) {
    return undefined
  }
  const lowerName = name.toLowerCase()
  return vmList.find((vm: PaletteVmSummary): boolean =>
    vm.name.toLowerCase() === lowerName || vm.name.toLowerCase().includes(lowerName)
  )
}

/**
 * Evaluates parameterized VM commands (`vm.start`, `vm.stop`, `vm.vnc`, `vm.console`, `vm.run`)
 * covering all 7 inline error paths without closing the palette on error.
 */
export function evaluateVmCommand(
  commandId: string,
  args: string[],
  vmList: PaletteVmSummary[]
): CommandEvaluationResult {
  if (commandId === 'vm.start' || commandId === 'vm.stop' || commandId === 'vm.vnc' || commandId === 'vm.console') {
    const vmName = args.join(' ').trim()
    const vm = findVmByNameInList(vmList, vmName)
    if (vm) {
      const actionMap: Record<string, 'start' | 'stop' | 'vnc' | 'console'> = {
        'vm.start': 'start',
        'vm.stop': 'stop',
        'vm.vnc': 'vnc',
        'vm.console': 'console'
      }
      return {
        handled: true,
        shouldClose: true,
        errorMessage: '',
        action: actionMap[commandId],
        vmId: vm.id,
        vmName: vm.name
      }
    }
    if (vmName) {
      return {
        handled: true,
        shouldClose: false,
        errorMessage: `找不到虚拟机: ${vmName}`
      }
    }
    return {
      handled: true,
      shouldClose: true,
      errorMessage: ''
    }
  }

  if (commandId === 'vm.run') {
    if (args.length < 2) {
      return {
        handled: true,
        shouldClose: false,
        errorMessage: '用法: /vm.run <虚拟机名> <命令>'
      }
    }
    const vmName = args[0]
    const command = args.slice(1).join(' ')
    const vm = findVmByNameInList(vmList, vmName)
    if (!vm) {
      return {
        handled: true,
        shouldClose: false,
        errorMessage: `找不到虚拟机: ${vmName}`
      }
    }
    if (vm.status !== 'running') {
      return {
        handled: true,
        shouldClose: false,
        errorMessage: `虚拟机 ${vmName} 未运行`
      }
    }
    return {
      handled: true,
      shouldClose: true,
      errorMessage: '',
      action: 'run',
      vmId: vm.id,
      vmName: vm.name,
      command: command
    }
  }

  return {
    handled: false,
    shouldClose: true,
    errorMessage: ''
  }
}

/**
 * Tracks focus restoration target ID when CommandPalette opens/closes.
 * Suppresses focus restoration when a command opens another modal/sheet
 * (`onCreateVm`, `onStartVm`, `onOpenConsole`, `onOpenSettings`).
 */
export function recordPaletteOpenTrigger(triggerId: string): PaletteFocusRestoreState {
  return {
    triggerId: triggerId,
    suppressRestore: false
  }
}

export function markModalHandoff(state: PaletteFocusRestoreState): PaletteFocusRestoreState {
  return {
    triggerId: state.triggerId,
    suppressRestore: true
  }
}

export function resolveFocusRestoreTarget(state: PaletteFocusRestoreState): string {
  if (state.suppressRestore || !state.triggerId) {
    return ''
  }
  return state.triggerId
}
