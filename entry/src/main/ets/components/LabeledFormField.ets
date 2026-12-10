/**
 * Shared labeled form field wrapper component.
 *
 * Ensures every TextInput, Slider, Select, Checkbox, Radio, and Toggle renders a
 * persistent visible label and exposes programmatic accessibility metadata
 * (WCAG 2.2 SC 1.3.1, SC 3.3.2, SC 4.1.2, Technique G131).
 *
 * Compatible with HarmonyOS SDK 5.0.5(17) and 5.1.0(18).
 */

import { AccessibleAttributeModifier } from '../common/TouchTarget'

@Component
export struct LabeledFormField {
  // Required persistent visible label
  @Prop label: ResourceStr = ''
  // Optional current value readout (e.g., "6 GB" for sliders)
  @Prop valueText: string = ''
  // Optional helper or instruction text rendered below the control
  @Prop helperText: ResourceStr = ''
  // Optional accessibility description override
  @Prop description: ResourceStr = ''
  // Layout orientation: false = stacked label above control, true = horizontal row
  @Prop inline: boolean = false
  // Fixed label width when inline is true (0 = natural width)
  @Prop labelWidth: number = 0
  // Whether to group label + control as one accessibility node.
  // Keep false when the row contains multiple separately focusable interactive children.
  @Prop groupAccessibility: boolean = false
  // Visual customization
  @Prop labelFontSize: number = 14
  @Prop labelColor: ResourceColor = $r('app.color.text_primary')
  @Prop valueColor: ResourceColor = $r('app.color.text_secondary')
  @Prop helperColor: ResourceColor = $r('app.color.text_tertiary')
  @Prop bottomMargin: number = 12

  @Builder
  private defaultContent(): void {}

  @BuilderParam content: () => void = this.defaultContent

  build() {
    Column() {
      if (this.inline) {
        Row() {
          if (this.labelWidth > 0) {
            Text(this.label)
              .fontSize(this.labelFontSize)
              .fontColor(this.labelColor)
              .fontWeight(FontWeight.Medium)
              .width(this.labelWidth)
              .margin({ right: 8 })
          } else {
            Text(this.label)
              .fontSize(this.labelFontSize)
              .fontColor(this.labelColor)
              .fontWeight(FontWeight.Medium)
              .margin({ right: 12 })
          }

          Row() {
            this.content()
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        Row() {
          Text(this.label)
            .fontSize(this.labelFontSize)
            .fontColor(this.labelColor)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)

          if (this.valueText.length > 0) {
            Text(this.valueText)
              .fontSize(13)
              .fontColor(this.valueColor)
          }
        }
        .width('100%')
        .margin({ bottom: 6 })

        Column() {
          this.content()
        }
        .width('100%')
      }

      if (this.helperText !== '') {
        Text(this.helperText)
          .fontSize(12)
          .fontColor(this.helperColor)
          .width('100%')
          .margin({ top: 6 })
      }
    }
    .width('100%')
    .margin({ bottom: this.bottomMargin })
    .accessibilityGroup(this.groupAccessibility)
    .attributeModifier(
      new AccessibleAttributeModifier(
        this.groupAccessibility ? this.label : '',
        this.description
      )
    )
  }
}
