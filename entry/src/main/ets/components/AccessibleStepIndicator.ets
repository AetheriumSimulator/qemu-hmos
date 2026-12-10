/**
 * Shared accessible wizard step indicator component.
 *
 * Replaces color-only step dots with:
 * - Explicit text progress (`步骤 X / Y · 标题`) per WCAG 2.2 Technique G14
 * - Checkmark icons inside completed step circles
 * - Larger ringed badge for the current step
 * - Single grouped `.accessibilityText(...)` summary for HarmonyOS ScreenReader
 *
 * Compatible with HarmonyOS SDK 5.0.5(17) and 5.1.0(18).
 */

@Component
export struct AccessibleStepIndicator {
  @Prop steps: string[] = []
  @Prop currentIndex: number = 0
  @Prop stepTitle: string = ''

  private getClampedStepNumber(): number {
    if (this.steps.length === 0) {
      return 1
    }
    const clamped = Math.max(0, Math.min(this.steps.length - 1, this.currentIndex))
    return clamped + 1
  }

  private getProgressSummary(): string {
    const total = Math.max(1, this.steps.length)
    const current = this.getClampedStepNumber()
    return this.stepTitle.length > 0
      ? `步骤 ${current} / ${total} · ${this.stepTitle}`
      : `步骤 ${current} / ${total}`
  }

  build() {
    Column({ space: 10 }) {
      Text(this.getProgressSummary())
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_secondary'))

      Row() {
        ForEach(this.steps, (step: string, index: number) => {
          // Step node: completed (checkmark), current (larger ringed badge), upcoming (muted outline)
          if (index < this.currentIndex) {
            Row() {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(10)
                .fontColor([Color.White])
                .accessibilityLevel('no')
            }
            .width(18)
            .height(18)
            .borderRadius(9)
            .backgroundColor($r('app.color.selection_border'))
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .accessibilityLevel('no')
          } else if (index === this.currentIndex) {
            Row() {
              Text(`${index + 1}`)
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.selection_border'))
            }
            .width(24)
            .height(24)
            .borderRadius(12)
            .backgroundColor($r('app.color.selection_surface'))
            .border({ width: 2, color: $r('app.color.selection_border') })
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .accessibilityLevel('no')
          } else {
            Row()
              .width(12)
              .height(12)
              .borderRadius(6)
              .backgroundColor(Color.Transparent)
              .border({ width: 1.5, color: $r('app.color.divider') })
              .accessibilityLevel('no')
          }

          if (index < this.steps.length - 1) {
            Row()
              .width(14)
              .height(index < this.currentIndex ? 2.5 : 1.5)
              .backgroundColor(
                index < this.currentIndex
                  ? $r('app.color.selection_border')
                  : $r('app.color.divider')
              )
              .margin({ left: 2, right: 2 })
              .accessibilityLevel('no')
          }
        }, (step: string) => step)
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .margin({ bottom: 20 })
    .accessibilityGroup(true)
    .accessibilityText(this.getProgressSummary())
  }
}
