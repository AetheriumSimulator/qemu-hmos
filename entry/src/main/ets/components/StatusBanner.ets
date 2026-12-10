/**
 * Reusable inline status/error banner component.
 *
 * Pairs an explicit badge and text prefix with high-contrast styling and
 * HarmonyOS accessibility attributes (WCAG 3.3.1, 4.1.3).
 */
export type StatusBannerTone = 'error' | 'warning' | 'info' | 'success'

@Component
export struct StatusBanner {
  @Prop message: string = ''
  @Prop tone: StatusBannerTone = 'error'

  private getPrefix(): string {
    switch (this.tone) {
      case 'warning':
        return '警告：'
      case 'info':
        return '提示：'
      case 'success':
        return '完成：'
      default:
        return '错误：'
    }
  }

  private getBadgeSymbol(): string {
    switch (this.tone) {
      case 'warning':
        return '!'
      case 'info':
        return 'i'
      case 'success':
        return '✓'
      default:
        return '!'
    }
  }

  private getForegroundColor(): string {
    switch (this.tone) {
      case 'warning':
        return '#8A4B00'
      case 'info':
        return '#0B5394'
      case 'success':
        return '#1B5E20'
      default:
        return '#B71C1C'
    }
  }

  private getBackgroundColor(): string {
    switch (this.tone) {
      case 'warning':
        return '#FFF8E1'
      case 'info':
        return '#EBF5FF'
      case 'success':
        return '#E8F5E9'
      default:
        return '#FFF2F2'
    }
  }

  private getBorderColor(): string {
    switch (this.tone) {
      case 'warning':
        return '#FFB74D'
      case 'info':
        return '#64B5F6'
      case 'success':
        return '#81C784'
      default:
        return '#E57373'
    }
  }

  build() {
    if (this.message.trim().length > 0) {
      Row({ space: 8 }) {
        Text(this.getBadgeSymbol())
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .width(18)
          .height(18)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.getForegroundColor())
          .borderRadius(9)
          .accessibilityLevel('no')

        Text(`${this.getPrefix()}${this.message}`)
          .fontSize(13)
          .fontColor(this.getForegroundColor())
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .backgroundColor(this.getBackgroundColor())
      .borderRadius(8)
      .border({ width: 1, color: this.getBorderColor() })
      .alignItems(VerticalAlign.Center)
      .accessibilityGroup(true)
      .accessibilityText(`${this.getPrefix()}${this.message}`)
      .accessibilityDescription(this.message)
    }
  }
}
