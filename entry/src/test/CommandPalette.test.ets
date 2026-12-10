import { describe, it, expect } from '@ohos/hypium';
import {
  type VMInfo,
  CommandPaletteKeyCodes,
  clampSelectionIndex,
  computeSelectionScrollOffset,
  canExitCommandModeOnBackspace,
  resolvePaletteKeyAction,
  validateVmTargetCommand,
  validateVmRunCommand,
  CommandPaletteFocusTracker
} from '../main/ets/utils/CommandPaletteLogic';

const SAMPLE_VMS: VMInfo[] = [
  { id: 'vm-1', name: 'Ubuntu-24', status: 'running', osType: 'Linux' },
  { id: 'vm-2', name: 'Windows-11', status: 'stopped', osType: 'Windows' }
];

export default function commandPaletteTest() {
  describe('CommandPaletteTest', () => {
    it('clamps selection bounds and guards empty results', 0, () => {
      expect(clampSelectionIndex(0, 1, 0)).assertEqual(0);
      expect(clampSelectionIndex(3, -1, 0)).assertEqual(0);
      expect(clampSelectionIndex(0, -1, 3)).assertEqual(0);
      expect(clampSelectionIndex(0, 1, 3)).assertEqual(1);
      expect(clampSelectionIndex(2, 1, 3)).assertEqual(2);
      expect(clampSelectionIndex(2, -1, 3)).assertEqual(1);
    });

    it('computes scroll offset to keep selected row in view', 0, () => {
      // Row 0 at top of viewport -> already visible
      expect(computeSelectionScrollOffset(0, 0, 400)).assertNull();
      // Row 8 bottom = 8 + 9*56 = 512 > 400 -> scrolls down to 120
      expect(computeSelectionScrollOffset(8, 0, 400)).assertEqual(120);
      // Row 1 top = 8 + 56 = 64 < scrollY 120 -> scrolls up to 56
      expect(computeSelectionScrollOffset(1, 120, 400)).assertEqual(56);
    });

    it('maps Escape key down to close and ignores key up', 0, () => {
      expect(resolvePaletteKeyAction(true, CommandPaletteKeyCodes.ESCAPE, false, '', false))
        .assertEqual('close');
      expect(resolvePaletteKeyAction(false, CommandPaletteKeyCodes.ESCAPE, false, '', false))
        .assertEqual('none');
    });

    it('maps Up, Down, and Tab keys on key down', 0, () => {
      expect(resolvePaletteKeyAction(true, CommandPaletteKeyCodes.DPAD_UP, false, '', false))
        .assertEqual('move_up');
      expect(resolvePaletteKeyAction(true, CommandPaletteKeyCodes.DPAD_DOWN, false, '', false))
        .assertEqual('move_down');
      expect(resolvePaletteKeyAction(true, CommandPaletteKeyCodes.TAB, false, '', false))
        .assertEqual('trap_tab');
    });

    it('handles Backspace command-mode exit and guards non-empty or transitioning state', 0, () => {
      expect(canExitCommandModeOnBackspace(true, '', false)).assertTrue();
      expect(resolvePaletteKeyAction(true, CommandPaletteKeyCodes.DEL, true, '', false))
        .assertEqual('backspace_exit');

      // Must not exit when query is non-empty, not in command mode, or transitioning
      expect(canExitCommandModeOnBackspace(true, 'vm', false)).assertFalse();
      expect(resolvePaletteKeyAction(true, CommandPaletteKeyCodes.DEL, true, 'vm', false))
        .assertEqual('none');
      expect(canExitCommandModeOnBackspace(false, '', false)).assertFalse();
      expect(canExitCommandModeOnBackspace(true, '', true)).assertFalse();
      expect(resolvePaletteKeyAction(true, CommandPaletteKeyCodes.DEL, true, '', true))
        .assertEqual('none');
    });

    it('validates all 7 command error paths without closing on failure', 0, () => {
      // 1-4: vm.start, vm.stop, vm.vnc, vm.console missing VM
      const startMissing = validateVmTargetCommand(SAMPLE_VMS, ['ghost-start']);
      expect(startMissing.valid).assertFalse();
      expect(startMissing.errorMessage).assertEqual('找不到虚拟机: ghost-start');

      const stopMissing = validateVmTargetCommand(SAMPLE_VMS, ['ghost-stop']);
      expect(stopMissing.valid).assertFalse();
      expect(stopMissing.errorMessage).assertEqual('找不到虚拟机: ghost-stop');

      const vncMissing = validateVmTargetCommand(SAMPLE_VMS, ['ghost-vnc']);
      expect(vncMissing.valid).assertFalse();
      expect(vncMissing.errorMessage).assertEqual('找不到虚拟机: ghost-vnc');

      const consoleMissing = validateVmTargetCommand(SAMPLE_VMS, ['ghost-console']);
      expect(consoleMissing.valid).assertFalse();
      expect(consoleMissing.errorMessage).assertEqual('找不到虚拟机: ghost-console');

      // 5: vm.run with fewer than 2 args
      const runTooFewArgs = validateVmRunCommand(SAMPLE_VMS, ['Ubuntu-24']);
      expect(runTooFewArgs.valid).assertFalse();
      expect(runTooFewArgs.errorMessage).assertEqual('用法: /vm.run <虚拟机名> <命令>');

      // 6: vm.run on stopped VM
      const runStoppedVm = validateVmRunCommand(SAMPLE_VMS, ['Windows-11', 'whoami']);
      expect(runStoppedVm.valid).assertFalse();
      expect(runStoppedVm.errorMessage).assertEqual('虚拟机 Windows-11 未运行');

      // 7: vm.run on unknown VM
      const runMissingVm = validateVmRunCommand(SAMPLE_VMS, ['missing-vm', 'ls']);
      expect(runMissingVm.valid).assertFalse();
      expect(runMissingVm.errorMessage).assertEqual('找不到虚拟机: missing-vm');

      // Valid paths succeed
      const validTarget = validateVmTargetCommand(SAMPLE_VMS, ['Ubuntu-24']);
      expect(validTarget.valid).assertTrue();
      expect(validTarget.vm?.id).assertEqual('vm-1');

      const validRun = validateVmRunCommand(SAMPLE_VMS, ['Ubuntu-24', 'uname', '-a']);
      expect(validRun.valid).assertTrue();
      expect(validRun.vm?.id).assertEqual('vm-1');
      expect(validRun.command).assertEqual('uname -a');
    });

    it('tracks focus-trigger restoration and suppresses it for modal handoffs', 0, () => {
      const tracker = new CommandPaletteFocusTracker();

      // Title bar trigger restores on plain close
      tracker.open('titlebar_search_trigger');
      expect(tracker.getTriggerId()).assertEqual('titlebar_search_trigger');
      expect(tracker.consumeRestoreTarget(true)).assertEqual('titlebar_search_trigger');
      expect(tracker.consumeRestoreTarget(true)).assertEqual('');

      // Sidebar trigger restores on plain close
      tracker.open('sidebar_search_trigger');
      expect(tracker.consumeRestoreTarget(true)).assertEqual('sidebar_search_trigger');

      // Opening another sheet/wizard (onCreateVm, onStartVm, onOpenConsole, onOpenSettings) suppresses restore
      tracker.open('titlebar_search_trigger');
      tracker.suppressRestore();
      expect(tracker.isRestoreSuppressed()).assertTrue();
      expect(tracker.consumeRestoreTarget(true)).assertEqual('');
      expect(tracker.isRestoreSuppressed()).assertFalse();
    });
  });
}
