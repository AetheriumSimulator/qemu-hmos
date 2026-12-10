import { describe, it, expect } from '@ohos/hypium'
import {
  PaletteVmSummary,
  computeNextSelectionIndex,
  shouldExitCommandModeOnBackspace,
  evaluateVmCommand,
  recordPaletteOpenTrigger,
  markModalHandoff,
  resolveFocusRestoreTarget
} from '../main/ets/components/CommandPaletteLogic'

export default function commandPaletteTest() {
  describe('CommandPaletteLogic', () => {
    const sampleVms: PaletteVmSummary[] = [
      { id: 'vm-1', name: 'Win11-ARM', status: 'running', osType: 'Windows' },
      { id: 'vm-2', name: 'Ubuntu-ARM', status: 'stopped', osType: 'Linux' }
    ]

    it('clampsSelectionBoundsSafely', 0, () => {
      // Empty results always stay at 0
      expect(computeNextSelectionIndex(0, 1, 0)).assertEqual(0)
      expect(computeNextSelectionIndex(0, -1, 0)).assertEqual(0)
      // Upper and lower bounds
      expect(computeNextSelectionIndex(0, -1, 3)).assertEqual(0)
      expect(computeNextSelectionIndex(0, 1, 3)).assertEqual(1)
      expect(computeNextSelectionIndex(2, 1, 3)).assertEqual(2)
      expect(computeNextSelectionIndex(2, -1, 3)).assertEqual(1)
    })

    it('guardsBackspaceCommandModeExit', 0, () => {
      // Exits command mode only when empty and not transitioning
      expect(shouldExitCommandModeOnBackspace(true, '', false)).assertTrue()
      expect(shouldExitCommandModeOnBackspace(true, '', true)).assertFalse()
      expect(shouldExitCommandModeOnBackspace(true, 'vm', false)).assertFalse()
      expect(shouldExitCommandModeOnBackspace(false, '', false)).assertFalse()
    })

    it('reportsAllSevenCommandErrorPathsWithoutClosing', 0, () => {
      // 1. vm.start missing VM
      const startErr = evaluateVmCommand('vm.start', ['MissingVM'], sampleVms)
      expect(startErr.shouldClose).assertFalse()
      expect(startErr.errorMessage).assertContain('找不到虚拟机: MissingVM')

      // 2. vm.stop missing VM
      const stopErr = evaluateVmCommand('vm.stop', ['MissingVM'], sampleVms)
      expect(stopErr.shouldClose).assertFalse()
      expect(stopErr.errorMessage).assertContain('找不到虚拟机: MissingVM')

      // 3. vm.vnc missing VM
      const vncErr = evaluateVmCommand('vm.vnc', ['MissingVM'], sampleVms)
      expect(vncErr.shouldClose).assertFalse()
      expect(vncErr.errorMessage).assertContain('找不到虚拟机: MissingVM')

      // 4. vm.console missing VM
      const consoleErr = evaluateVmCommand('vm.console', ['MissingVM'], sampleVms)
      expect(consoleErr.shouldClose).assertFalse()
      expect(consoleErr.errorMessage).assertContain('找不到虚拟机: MissingVM')

      // 5. vm.run insufficient args
      const runUsageErr = evaluateVmCommand('vm.run', ['Win11-ARM'], sampleVms)
      expect(runUsageErr.shouldClose).assertFalse()
      expect(runUsageErr.errorMessage).assertContain('用法: /vm.run <虚拟机名> <命令>')

      // 6. vm.run target VM not running
      const runStoppedErr = evaluateVmCommand('vm.run', ['Ubuntu-ARM', 'ls'], sampleVms)
      expect(runStoppedErr.shouldClose).assertFalse()
      expect(runStoppedErr.errorMessage).assertContain('虚拟机 Ubuntu-ARM 未运行')

      // 7. vm.run target VM missing
      const runMissingErr = evaluateVmCommand('vm.run', ['GhostVM', 'ls'], sampleVms)
      expect(runMissingErr.shouldClose).assertFalse()
      expect(runMissingErr.errorMessage).assertContain('找不到虚拟机: GhostVM')
    })

    it('executesValidVmCommandsAndCloses', 0, () => {
      const startOk = evaluateVmCommand('vm.start', ['Ubuntu-ARM'], sampleVms)
      expect(startOk.shouldClose).assertTrue()
      expect(startOk.errorMessage).assertEqual('')
      expect(startOk.vmId).assertEqual('vm-2')

      const runOk = evaluateVmCommand('vm.run', ['Win11-ARM', 'uname', '-a'], sampleVms)
      expect(runOk.shouldClose).assertTrue()
      expect(runOk.errorMessage).assertEqual('')
      expect(runOk.command).assertEqual('uname -a')
    })

    it('tracksFocusTriggerRestorationAndModalHandoff', 0, () => {
      // Closing via Escape or backdrop restores focus to trigger
      const openedFromTitlebar = recordPaletteOpenTrigger('titlebar_search_trigger')
      expect(resolveFocusRestoreTarget(openedFromTitlebar)).assertEqual('titlebar_search_trigger')

      // Opening another modal/sheet suppresses trigger focus restoration
      const handedOff = markModalHandoff(openedFromTitlebar)
      expect(resolveFocusRestoreTarget(handedOff)).assertEqual('')

      // Empty trigger ID produces no restore target
      const openedViaShortcut = recordPaletteOpenTrigger('')
      expect(resolveFocusRestoreTarget(openedViaShortcut)).assertEqual('')
    })
  })
}
