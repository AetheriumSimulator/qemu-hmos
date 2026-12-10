/**
 * Reusable inline form field error component.
 *
 * Conveys errors via an explicit icon and label prefix in addition to
 * high-contrast color so users do not rely on red text alone (WCAG 3.3.1 / G83).
 */
@Component
export struct FormFieldError {
  @Prop message: string = ''
  @Prop fieldName: string = ''

  private accessibleLabel(): string {
    const prefix = this.fieldName ? `${this.fieldName}错误：` : '输入错误：'
    return `${prefix}${this.message}`
  }

  build() {
    if (this.message.trim().length > 0) {
      Row({ space: 6 }) {
        Text('!')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .width(18)
          .height(18)
          .textAlign(TextAlign.Center)
          .backgroundColor('#B71C1C')
          .borderRadius(9)
          .accessibilityLevel('no')

        Text(`错误：${this.message}`)
          .fontSize(12)
          .fontColor('#B71C1C')
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .backgroundColor('#FFF2F2')
      .borderRadius(8)
      .border({ width: 1, color: '#E57373' })
      .alignItems(VerticalAlign.Center)
      .accessibilityGroup(true)
      .accessibilityText(this.accessibleLabel())
      .accessibilityDescription(this.message)
    }
  }
}
