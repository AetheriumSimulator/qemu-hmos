/**
 * Shared ArkUI touch-target tokens and AttributeModifier helpers.
 *
 * Aligns interactive control hit areas with:
 * - WCAG 2.2 SC 2.5.8 Target Size (Minimum): 24x24vp
 * - WCAG 2.2 SC 2.5.5 Target Size (Enhanced): 44x44vp
 * - WCAG 2.2 Technique C42: constraintSize minWidth/minHeight & spacing
 *
 * Compatible with HarmonyOS SDK 5.0.5(17) and 5.1.0(18).
 */

export const MIN_TARGET_SIZE: number = 24
export const STANDARD_TOUCH_TARGET: number = 44
export const MIN_TARGET_SPACING: number = 8

export interface HitAreaRect {
  x: number
  y: number
  width: number
  height: number
}

/**
 * Computes a centered responseRegion rectangle expanding a compact visual control
 * to at least the requested touch target dimensions without altering layout size.
 */
export function createCenteredResponseRegion(
  visualWidth: number,
  visualHeight: number,
  targetWidth: number = STANDARD_TOUCH_TARGET,
  targetHeight: number = STANDARD_TOUCH_TARGET
): HitAreaRect {
  const effectiveW = Math.max(visualWidth, targetWidth)
  const effectiveH = Math.max(visualHeight, targetHeight)
  const offsetX = Math.round((visualWidth - effectiveW) / 2)
  const offsetY = Math.round((visualHeight - effectiveH) / 2)
  return {
    x: offsetX,
    y: offsetY,
    width: effectiveW,
    height: effectiveH
  }
}

/**
 * Enforces a minimum layout touch target via constraintSize({ minWidth, minHeight }).
 * Preferred over negative responseRegion offsets whenever container space permits,
 * so HarmonyOS ScreenReader focus bounds match the full interactive area.
 */
export class MinTouchTargetModifier implements AttributeModifier<CommonAttribute> {
  private minWidth: number
  private minHeight: number

  constructor(
    minWidth: number = STANDARD_TOUCH_TARGET,
    minHeight: number = STANDARD_TOUCH_TARGET
  ) {
    this.minWidth = Math.max(MIN_TARGET_SIZE, minWidth)
    this.minHeight = Math.max(MIN_TARGET_SIZE, minHeight)
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    instance.constraintSize({
      minWidth: this.minWidth,
      minHeight: this.minHeight
    })
  }
}

/**
 * Ensures inline text action triggers (such as "查看详情" or "取消") meet the
 * 44vp touch target height and >= 24vp minimum width while remaining visually compact.
 */
export class InlineLinkTouchTargetModifier implements AttributeModifier<CommonAttribute> {
  private minWidth: number
  private minHeight: number

  constructor(
    minWidth: number = STANDARD_TOUCH_TARGET,
    minHeight: number = STANDARD_TOUCH_TARGET
  ) {
    this.minWidth = Math.max(MIN_TARGET_SIZE, minWidth)
    this.minHeight = Math.max(MIN_TARGET_SIZE, minHeight)
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    instance
      .constraintSize({
        minWidth: this.minWidth,
        minHeight: this.minHeight
      })
      .padding({ left: 8, right: 8, top: 6, bottom: 6 })
  }
}

/**
 * Expands the interactive touch region of visually compact controls (such as
 * 24-32vp floating badges or drag handles) using responseRegion without bloating
 * visual layout dimensions.
 */
export class ExpandedHitAreaModifier implements AttributeModifier<CommonAttribute> {
  private region: HitAreaRect

  constructor(
    visualWidth: number,
    visualHeight: number,
    targetWidth: number = STANDARD_TOUCH_TARGET,
    targetHeight: number = STANDARD_TOUCH_TARGET
  ) {
    this.region = createCenteredResponseRegion(visualWidth, visualHeight, targetWidth, targetHeight)
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    instance.responseRegion({
      x: this.region.x,
      y: this.region.y,
      width: this.region.width,
      height: this.region.height
    })
  }
}
