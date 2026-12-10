import { describe, beforeAll, beforeEach, afterEach, afterAll, it, expect } from '@ohos/hypium';
import {
  KeySym,
  MODIFIER_KEY_METADATA,
  NAV_KEY_METADATA,
  VirtualKeyHubController
} from '../main/ets/components/VirtualKeyHub';
import { AccessibilityAnnouncer, stripDecorativeEmojis } from '../main/ets/utils/AccessibilityAnnouncer';

export default function localUnitTest() {
  describe('localUnitTest', () => {
    beforeAll(() => {
    });
    beforeEach(() => {
    });
    afterEach(() => {
    });
    afterAll(() => {
    });
    it('assertContain', 0, () => {
      let a = 'abc';
      let b = 'b';
      expect(a).assertContain(b);
      expect(a).assertEqual(a);
    });

    it('virtualKeyHubSingleActivationModifierLockAndUnlock', 0, () => {
      const downs: number[] = [];
      const ups: number[] = [];
      const announcements: string[] = [];
      const controller = new VirtualKeyHubController(
        {
          onKeyDown: (keysym: number) => downs.push(keysym),
          onKeyUp: (keysym: number) => ups.push(keysym)
        },
        (msg: string) => announcements.push(msg)
      );

      expect(controller.toggleModifier(KeySym.Control_L)).assertTrue();
      expect(controller.isModifierLocked(KeySym.Control_L)).assertTrue();
      expect(downs.length).assertEqual(1);
      expect(downs[0]).assertEqual(KeySym.Control_L);

      expect(controller.toggleModifier(KeySym.Control_L)).assertFalse();
      expect(controller.isModifierLocked(KeySym.Control_L)).assertFalse();
      expect(ups.length).assertEqual(1);
      expect(ups[0]).assertEqual(KeySym.Control_L);
      expect(announcements.length).assertEqual(2);
    });

    it('virtualKeyHubTracksSuperLAndSuperRIndependentlyAndAutoReleases', 0, () => {
      const combos: number[][] = [];
      const ups: number[] = [];
      const controller = new VirtualKeyHubController({
        onCombo: (mods: number[], _key: number) => combos.push(mods),
        onKeyUp: (keysym: number) => ups.push(keysym)
      });

      controller.toggleModifier(KeySym.Super_R);
      expect(controller.isModifierLocked(KeySym.Super_R)).assertTrue();
      expect(controller.isModifierLocked(KeySym.Super_L)).assertFalse();

      controller.sendKeyWithModifiers(KeySym.Tab);
      expect(combos.length).assertEqual(1);
      expect(combos[0][0]).assertEqual(KeySym.Super_R);
      expect(controller.isModifierLocked(KeySym.Super_R)).assertFalse();
      expect(ups.includes(KeySym.Super_R)).assertTrue();
    });

    it('virtualKeyHubResetModifiersReleasesAllLockedKeys', 0, () => {
      const ups: number[] = [];
      const controller = new VirtualKeyHubController({
        onKeyUp: (keysym: number) => ups.push(keysym)
      });

      controller.toggleModifier(KeySym.Control_L);
      controller.toggleModifier(KeySym.Alt_L);
      controller.toggleModifier(KeySym.Super_L);
      controller.resetModifiers();

      expect(controller.hasAnyLockedModifier()).assertFalse();
      expect(ups.includes(KeySym.Control_L)).assertTrue();
      expect(ups.includes(KeySym.Alt_L)).assertTrue();
      expect(ups.includes(KeySym.Super_L)).assertTrue();
    });

    it('virtualKeyHubHasNonEmptyAccessibilityLabelsForAllModifierAndNavKeys', 0, () => {
      for (const key of MODIFIER_KEY_METADATA) {
        expect(key.accessibilityLabel.trim().length > 0).assertTrue();
      }
      for (const key of NAV_KEY_METADATA) {
        expect(key.accessibilityLabel.trim().length > 0).assertTrue();
      }
    });

    it('accessibilityAnnouncerDeduplicatesThrottlesAndStripsEmojis', 0, () => {
      let nowMs = 1000;
      const sent: string[] = [];
      const announcer = new AccessibilityAnnouncer(
        (text: string) => sent.push(text),
        (): number => nowMs
      );

      expect(stripDecorativeEmojis('✅ 已连接')).assertEqual('已连接');
      expect(announcer.announcePolite('✅ 已连接', 'vnc', 1000)).assertTrue();
      // Deduplicated within window
      nowMs += 200;
      expect(announcer.announcePolite('✅ 已连接', 'vnc', 1000)).assertFalse();
      // Throttled under same key
      nowMs += 200;
      expect(announcer.announcePolite('🔗 连接中', 'vnc', 1000)).assertFalse();
      // Assertive bypasses throttle & dedupe
      expect(announcer.announceAssertive('❌ 连接失败')).assertTrue();
      expect(sent.length).assertEqual(2);
      expect(sent[0]).assertEqual('已连接');
      expect(sent[1]).assertEqual('连接失败');
    });
  });
}