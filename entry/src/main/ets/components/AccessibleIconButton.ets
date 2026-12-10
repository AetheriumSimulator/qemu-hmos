/**
 * Shared accessible icon-only button component.
 *
 * - Enforces a required `label` bound to `.accessibilityText(this.label)` (WCAG SC 1.1.1 / 4.1.2).
 * - Reuses shared TouchTarget tokens (`STANDARD_TOUCH_TARGET = 44`) to guarantee a >= 44x44vp
 *   effective touch envelope while preserving compact visual icon circles.
 * - Uses native `Button` so HarmonyOS provides built-in button role, keyboard focus,
 *   and single Enter/Space activation without double-firing.
 * - Compatible with HarmonyOS SDK 5.0.5(17) and 5.1.0(18).
 */

import {
  STANDARD_TOUCH_TARGET,
  MinTouchTargetModifier,
  ExpandedHitAreaModifier,
  AccessibleAttributeModifier
} from '../common/TouchTarget'

@Component
export struct AccessibleIconButton {
  // Required accessible name announced by HarmonyOS ScreenReader
  @Prop label: ResourceStr = ''
  // Optional secondary hint / description
  @Prop description: ResourceStr = ''
  // Icon content (provide one of symbol, iconText, or iconImage)
  @Prop symbol?: Resource = undefined
  @Prop iconText: string = ''
  @Prop iconImage?: Resource = undefined
  // Visual styling
  @Prop iconSize: number = 18
  @Prop iconColor: ResourceColor = $r('app.color.text_secondary')
  @Prop buttonBgColor: ResourceColor = Color.Transparent
  @Prop visualSize: number = 36
  @Prop touchWidth: number = STANDARD_TOUCH_TARGET
  @Prop touchHeight: number = STANDARD_TOUCH_TARGET
  @Prop buttonRadius: number = 8
  @Prop isCircle: boolean = false
  @Prop useResponseRegion: boolean = false
  @Prop isEnabled: boolean = true
  @Prop isSelected?: boolean = undefined
  // Optional menu items (preserves bindMenu behavior on card/overflow buttons)
  menuItems?: MenuElement[] = undefined
  // Interaction callbacks
  onActivate?: () => void = undefined
  onHoverChange?: (isHover: boolean) => void = undefined

  @State private isFocused: boolean = false

  private getEffectiveTouchWidth(): number {
    return Math.max(this.touchWidth, STANDARD_TOUCH_TARGET)
  }

  private getEffectiveTouchHeight(): number {
    return Math.max(this.touchHeight, STANDARD_TOUCH_TARGET)
  }

  @Builder
  private renderIcon() {
    if (this.symbol !== undefined) {
      SymbolGlyph(this.symbol)
        .fontSize(this.iconSize)
        .fontColor([this.iconColor])
        .accessibilityLevel('no')
    } else if (this.iconImage !== undefined) {
      Image(this.iconImage)
        .width(this.iconSize)
        .height(this.iconSize)
        .accessibilityLevel('no')
    } else {
      Text(this.iconText)
        .fontSize(this.iconSize)
        .fontColor(this.iconColor)
        .textAlign(TextAlign.Center)
        .accessibilityLevel('no')
    }
  }

  @Builder
  private renderVisualContent() {
    if (this.useResponseRegion) {
      this.renderIcon()
    } else {
      Row() {
        this.renderIcon()
      }
      .width(this.visualSize)
      .height(this.visualSize)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.buttonBgColor)
      .borderRadius(this.isCircle ? this.visualSize / 2 : this.buttonRadius)
    }
  }

  build() {
    if (this.menuItems !== undefined && this.menuItems.length > 0) {
      Button({
        type: this.isCircle && this.useResponseRegion ? ButtonType.Circle : ButtonType.Normal,
        stateEffect: true
      }) {
        this.renderVisualContent()
      }
      .width(this.useResponseRegion ? this.visualSize : undefined)
      .height(this.useResponseRegion ? this.visualSize : undefined)
      .padding(0)
      .backgroundColor(this.useResponseRegion ? this.buttonBgColor : Color.Transparent)
      .borderRadius(this.isCircle ? this.visualSize / 2 : this.buttonRadius)
      .border({
        width: this.isFocused ? 2 : 0,
        color: $r('app.color.focus_ring')
      })
      .attributeModifier(
        new AccessibleAttributeModifier(
          this.label,
          this.description,
          this.useResponseRegion
            ? new ExpandedHitAreaModifier(
                this.visualSize,
                this.visualSize,
                this.getEffectiveTouchWidth(),
                this.getEffectiveTouchHeight()
              )
            : new MinTouchTargetModifier(
                this.getEffectiveTouchWidth(),
                this.getEffectiveTouchHeight()
              )
        )
      )
      .enabled(this.isEnabled)
      .focusable(this.isEnabled)
      .focusOnTouch(true)
      .accessibilitySelected(this.isSelected === true)
      .onFocus((): void => {
        this.isFocused = true
      })
      .onBlur((): void => {
        this.isFocused = false
      })
      .onHover((isHover: boolean): void => {
        if (this.onHoverChange) {
          this.onHoverChange(isHover)
        }
      })
      .bindMenu(this.menuItems)
    } else {
      Button({
        type: this.isCircle && this.useResponseRegion ? ButtonType.Circle : ButtonType.Normal,
        stateEffect: true
      }) {
        this.renderVisualContent()
      }
      .width(this.useResponseRegion ? this.visualSize : undefined)
      .height(this.useResponseRegion ? this.visualSize : undefined)
      .padding(0)
      .backgroundColor(this.useResponseRegion ? this.buttonBgColor : Color.Transparent)
      .borderRadius(this.isCircle ? this.visualSize / 2 : this.buttonRadius)
      .border({
        width: this.isFocused ? 2 : 0,
        color: $r('app.color.focus_ring')
      })
      .attributeModifier(
        new AccessibleAttributeModifier(
          this.label,
          this.description,
          this.useResponseRegion
            ? new ExpandedHitAreaModifier(
                this.visualSize,
                this.visualSize,
                this.getEffectiveTouchWidth(),
                this.getEffectiveTouchHeight()
              )
            : new MinTouchTargetModifier(
                this.getEffectiveTouchWidth(),
                this.getEffectiveTouchHeight()
              )
        )
      )
      .enabled(this.isEnabled)
      .focusable(this.isEnabled)
      .focusOnTouch(true)
      .accessibilitySelected(this.isSelected === true)
      .onFocus((): void => {
        this.isFocused = true
      })
      .onBlur((): void => {
        this.isFocused = false
      })
      .onHover((isHover: boolean): void => {
        if (this.onHoverChange) {
          this.onHoverChange(isHover)
        }
      })
      .onClick((): void => {
        if (this.onActivate) {
          this.onActivate()
        }
      })
    }
  }
}
