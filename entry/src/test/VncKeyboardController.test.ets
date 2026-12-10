import { describe, it, expect } from '@ohos/hypium'
import {
  VncKeyboardController,
  X11_KEYSYM_ALT_L,
  X11_KEYSYM_ALT_R,
  X11_KEYSYM_CONTROL_L,
  X11_KEYSYM_CONTROL_R,
  X11_KEYSYM_SHIFT_L
} from '../main/ets/utils/VncKeyboardController'

export default function vncKeyboardControllerTest() {
  describe('VncKeyboardControllerTest', () => {
    it('detectsCtrlAltEscAndReleasesHeldModifiers', 0, () => {
      const controller = new VncKeyboardController()

      const ctrlDown = controller.handleKey({ isDown: true, isUp: false, keyText: 'ControlLeft', keyCode: 2072 })
      expect(ctrlDown.shouldReleaseFocus).assertFalse()
      expect(controller.isControlHeld()).assertTrue()

      const altDown = controller.handleKey({ isDown: true, isUp: false, keyText: 'AltLeft', keyCode: 2046 })
      expect(altDown.shouldReleaseFocus).assertFalse()
      expect(controller.isAltHeld()).assertTrue()

      const escDown = controller.handleKey({ isDown: true, isUp: false, keyText: 'Escape', keyCode: 2052 })
      expect(escDown.shouldReleaseFocus).assertTrue()
      expect(escDown.keysymsToRelease.includes(X11_KEYSYM_CONTROL_L)).assertTrue()
      expect(escDown.keysymsToRelease.includes(X11_KEYSYM_ALT_L)).assertTrue()
      expect(controller.isControlHeld()).assertFalse()
      expect(controller.isAltHeld()).assertFalse()
    })

    it('detectsRightSideModifierKeyCodes', 0, () => {
      const controller = new VncKeyboardController()

      controller.handleKey({ isDown: true, isUp: false, keyCode: 2073 }) // Control_R
      controller.handleKey({ isDown: true, isUp: false, keyCode: 2075 }) // Alt_R
      const escDown = controller.handleKey({ isDown: true, isUp: false, keyCode: 2070 }) // Escape

      expect(escDown.shouldReleaseFocus).assertTrue()
      expect(escDown.keysymsToRelease.includes(X11_KEYSYM_CONTROL_R)).assertTrue()
      expect(escDown.keysymsToRelease.includes(X11_KEYSYM_ALT_R)).assertTrue()
    })

    it('forwardsNormalEscapeTabAndCtrlAltTWithoutReleasingFocus', 0, () => {
      const controller = new VncKeyboardController()

      const plainEsc = controller.handleKey({ isDown: true, isUp: false, keyText: 'Escape', keyCode: 2052 })
      expect(plainEsc.shouldReleaseFocus).assertFalse()

      const plainTab = controller.handleKey({ isDown: true, isUp: false, keyText: 'Tab', keyCode: 2049 })
      expect(plainTab.shouldReleaseFocus).assertFalse()

      controller.handleKey({ isDown: true, isUp: false, keyCode: 2045 }) // Control_L
      controller.handleKey({ isDown: true, isUp: false, keyCode: 2046 }) // Alt_L
      const ctrlAltT = controller.handleKey({ isDown: true, isUp: false, keyText: 't', keyCode: 2036 })
      expect(ctrlAltT.shouldReleaseFocus).assertFalse()
      expect(controller.isControlHeld()).assertTrue()
      expect(controller.isAltHeld()).assertTrue()
    })

    it('releasesAllHeldModifiersOnBlurReset', 0, () => {
      const controller = new VncKeyboardController()

      controller.handleKey({ isDown: true, isUp: false, keyCode: 2045 }) // Control_L
      controller.handleKey({ isDown: true, isUp: false, keyCode: 2044 }) // Shift_L

      const released = controller.releaseAllModifiers()
      expect(released.includes(X11_KEYSYM_CONTROL_L)).assertTrue()
      expect(released.includes(X11_KEYSYM_SHIFT_L)).assertTrue()
      expect(controller.getHeldModifiers().length).assertEqual(0)
    })
  })
}
