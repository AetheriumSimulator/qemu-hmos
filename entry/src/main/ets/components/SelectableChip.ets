/**
 * Shared accessible selectable chip component.
 *
 * Replaces color-only quick-select capsule buttons with:
 * - Leading `sys.symbol.checkmark` icon when selected (non-color cue)
 * - 2vp `selection_border` when selected vs 1vp `divider` when unselected
 * - `FontWeight.SemiBold` text weight when selected
 * - >= 44vp touch target height via MinTouchTargetModifier
 * - Visible focus ring and `.accessibilitySelected(this.isSelected)`
 *
 * Compatible with HarmonyOS SDK 5.0.5(17) and 5.1.0(18).
 */

import {
  STANDARD_TOUCH_TARGET,
  MIN_TARGET_SPACING,
  MinTouchTargetModifier
} from '../common/TouchTarget'

@Component
export struct SelectableChip {
  @Prop label: string = ''
  @Prop isSelected: boolean = false
  @Prop isEnabled: boolean = true
  onSelect?: () => void = undefined

  @State private isFocused: boolean = false

  build() {
    Button({ type: ButtonType.Capsule, stateEffect: true }) {
      Row({ space: 6 }) {
        if (this.isSelected) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(13)
            .fontColor([$r('app.color.selection_border')])
            .accessibilityLevel('no')
        }
        Text(this.label)
          .fontSize(14)
          .fontWeight(this.isSelected ? FontWeight.SemiBold : FontWeight.Normal)
          .fontColor(this.isSelected ? $r('app.color.selection_border') : $r('app.color.text_primary'))
      }
      .padding({ left: 14, right: 14 })
      .alignItems(VerticalAlign.Center)
    }
    .attributeModifier(new MinTouchTargetModifier(STANDARD_TOUCH_TARGET, STANDARD_TOUCH_TARGET))
    .backgroundColor(this.isSelected ? $r('app.color.selection_surface') : $r('app.color.card_background'))
    .border({
      width: this.isFocused ? 2 : (this.isSelected ? 2 : 1),
      color: this.isFocused
        ? $r('app.color.focus_ring')
        : (this.isSelected ? $r('app.color.selection_border') : $r('app.color.divider'))
    })
    .margin({ right: MIN_TARGET_SPACING, bottom: MIN_TARGET_SPACING })
    .enabled(this.isEnabled)
    .focusable(this.isEnabled)
    .focusOnTouch(true)
    .accessibilityText(this.label)
    .accessibilitySelected(this.isSelected)
    .onFocus((): void => {
      this.isFocused = true
    })
    .onBlur((): void => {
      this.isFocused = false
    })
    .onClick((): void => {
      if (this.isEnabled && this.onSelect) {
        this.onSelect()
      }
    })
  }
}
