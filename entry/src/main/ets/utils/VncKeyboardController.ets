/**
 * Pure keyboard state tracker for VNCNativeViewer host focus escape.
 *
 * Tracks held Control, Alt, and Shift keys across left/right key codes
 * and keyText variants, detects the Ctrl+Alt+Esc focus release shortcut,
 * and returns the X11 keysyms that must be released in the guest.
 */

export interface VncKeyInput {
  isDown: boolean
  isUp: boolean
  keyText?: string
  keyCode?: number
}

export interface VncKeyDecision {
  shouldReleaseFocus: boolean
  keysymsToRelease: number[]
}

export const X11_KEYSYM_SHIFT_L: number = 0xffe1
export const X11_KEYSYM_SHIFT_R: number = 0xffe2
export const X11_KEYSYM_CONTROL_L: number = 0xffe3
export const X11_KEYSYM_CONTROL_R: number = 0xffe4
export const X11_KEYSYM_ALT_L: number = 0xffe9
export const X11_KEYSYM_ALT_R: number = 0xffea
export const X11_KEYSYM_ESCAPE: number = 0xff1b

export class VncKeyboardController {
  private heldControlKeysyms: Set<number> = new Set()
  private heldAltKeysyms: Set<number> = new Set()
  private heldShiftKeysyms: Set<number> = new Set()

  public handleKey(input: VncKeyInput): VncKeyDecision {
    if (!input.isDown && !input.isUp) {
      return { shouldReleaseFocus: false, keysymsToRelease: [] }
    }

    const controlKeysym = this.matchControlKeysym(input)
    if (controlKeysym > 0) {
      this.updateModifierSet(this.heldControlKeysyms, controlKeysym, input.isDown)
      return { shouldReleaseFocus: false, keysymsToRelease: [] }
    }

    const altKeysym = this.matchAltKeysym(input)
    if (altKeysym > 0) {
      this.updateModifierSet(this.heldAltKeysyms, altKeysym, input.isDown)
      return { shouldReleaseFocus: false, keysymsToRelease: [] }
    }

    const shiftKeysym = this.matchShiftKeysym(input)
    if (shiftKeysym > 0) {
      this.updateModifierSet(this.heldShiftKeysyms, shiftKeysym, input.isDown)
      return { shouldReleaseFocus: false, keysymsToRelease: [] }
    }

    if (input.isDown && this.isEscapeKey(input) && this.isControlHeld() && this.isAltHeld()) {
      const keysymsToRelease = this.releaseAllModifiers()
      return {
        shouldReleaseFocus: true,
        keysymsToRelease: keysymsToRelease
      }
    }

    return { shouldReleaseFocus: false, keysymsToRelease: [] }
  }

  public isControlHeld(): boolean {
    return this.heldControlKeysyms.size > 0
  }

  public isAltHeld(): boolean {
    return this.heldAltKeysyms.size > 0
  }

  public isShiftHeld(): boolean {
    return this.heldShiftKeysyms.size > 0
  }

  public getHeldModifiers(): number[] {
    const held: number[] = []
    this.heldControlKeysyms.forEach((keysym: number) => held.push(keysym))
    this.heldAltKeysyms.forEach((keysym: number) => held.push(keysym))
    this.heldShiftKeysyms.forEach((keysym: number) => held.push(keysym))
    return held
  }

  public releaseAllModifiers(): number[] {
    const held = this.getHeldModifiers()
    this.reset()
    return held
  }

  public reset(): void {
    this.heldControlKeysyms.clear()
    this.heldAltKeysyms.clear()
    this.heldShiftKeysyms.clear()
  }

  private updateModifierSet(target: Set<number>, keysym: number, isDown: boolean): void {
    if (isDown) {
      target.add(keysym)
    } else {
      target.delete(keysym)
    }
  }

  private matchControlKeysym(input: VncKeyInput): number {
    const text = (input.keyText ?? '').trim()
    if (text === 'ControlRight' || text === 'CtrlRight' || text === 'Control_R') {
      return X11_KEYSYM_CONTROL_R
    }
    if (text === 'Control' || text === 'ControlLeft' || text === 'Ctrl' || text === 'CtrlLeft' || text === 'Control_L') {
      return X11_KEYSYM_CONTROL_L
    }
    if (text.length > 0) {
      return 0
    }
    const code = input.keyCode ?? 0
    if (code === 2073) {
      return X11_KEYSYM_CONTROL_R
    }
    if (code === 2045 || code === 2072) {
      return X11_KEYSYM_CONTROL_L
    }
    return 0
  }

  private matchAltKeysym(input: VncKeyInput): number {
    const text = (input.keyText ?? '').trim()
    if (text === 'AltRight' || text === 'Alt_R') {
      return X11_KEYSYM_ALT_R
    }
    if (text === 'Alt' || text === 'AltLeft' || text === 'Alt_L') {
      return X11_KEYSYM_ALT_L
    }
    if (text.length > 0) {
      return 0
    }
    const code = input.keyCode ?? 0
    if (code === 2075) {
      return X11_KEYSYM_ALT_R
    }
    if (code === 2046 || code === 2074) {
      return X11_KEYSYM_ALT_L
    }
    return 0
  }

  private matchShiftKeysym(input: VncKeyInput): number {
    const text = (input.keyText ?? '').trim()
    if (text === 'ShiftRight' || text === 'Shift_R') {
      return X11_KEYSYM_SHIFT_R
    }
    if (text === 'Shift' || text === 'ShiftLeft' || text === 'Shift_L') {
      return X11_KEYSYM_SHIFT_L
    }
    if (text.length > 0) {
      return 0
    }
    const code = input.keyCode ?? 0
    if (code === 2048 || code === 2071) {
      return X11_KEYSYM_SHIFT_R
    }
    if (code === 2044 || code === 2047) {
      return X11_KEYSYM_SHIFT_L
    }
    return 0
  }

  private isEscapeKey(input: VncKeyInput): boolean {
    const text = (input.keyText ?? '').trim()
    if (text === 'Escape' || text === 'Esc') {
      return true
    }
    if (text.length > 0) {
      return false
    }
    const code = input.keyCode ?? 0
    return code === 2052 || code === 2070
  }
}
