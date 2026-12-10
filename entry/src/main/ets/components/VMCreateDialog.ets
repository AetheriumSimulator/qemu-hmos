import type { VMCreateConfig } from '../types/legacy_vmcreate';
import { LabeledFormField } from './LabeledFormField';
import { STANDARD_TOUCH_TARGET, MinTouchTargetModifier } from '../common/TouchTarget';

@Component
export struct VMCreateDialog {
  @State name: string = '';
  @State osType: string = 'windows';
  @State isoPath: string = '';
  @State diskSize: number = 64;
  @State memory: number = 6144;
  @State cpuCount: number = 4;
  
  onConfirm: (config: VMCreateConfig) => void = () => {};
  onCancel: () => void = () => {};

  build() {
    Column() {
      Text('创建虚拟机')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .margin({ bottom: 20 })
      
      LabeledFormField({
        label: $r('app.string.a11y_vm_name_input'),
        bottomMargin: 16
      }) {
        TextInput({ text: this.name, placeholder: '请输入虚拟机名称' })
          .height(STANDARD_TOUCH_TARGET)
          .accessibilityText($r('app.string.a11y_vm_name_input'))
          .onChange((value: string) => { this.name = value; })
      }
      
      LabeledFormField({
        label: $r('app.string.a11y_vm_os_select'),
        inline: true,
        labelWidth: 80,
        bottomMargin: 16
      }) {
        Select([
          { value: 'windows' },
          { value: 'linux' }
        ])
          .selected(this.osType === 'windows' ? 0 : 1)
          .value(this.osType)
          .accessibilityText($r('app.string.a11y_vm_os_select'))
          .onSelect((index: number) => { 
            this.osType = index === 0 ? 'windows' : 'linux'; 
          })
      }
      
      LabeledFormField({
        label: $r('app.string.a11y_vm_iso_input'),
        bottomMargin: 16
      }) {
        TextInput({ text: this.isoPath, placeholder: '请输入 ISO 镜像路径' })
          .height(STANDARD_TOUCH_TARGET)
          .accessibilityText($r('app.string.a11y_vm_iso_input'))
          .onChange((value: string) => { this.isoPath = value; })
      }
      
      LabeledFormField({
        label: $r('app.string.a11y_vm_disk_slider'),
        valueText: `${this.diskSize}GB`,
        bottomMargin: 16
      }) {
        Slider({
          value: this.diskSize,
          min: 10,
          max: 500,
          step: 10
        })
          .accessibilityText($r('app.string.a11y_vm_disk_slider'))
          .accessibilityDescription(`${this.diskSize}GB`)
          .onChange((value: number) => { this.diskSize = value; })
      }
      
      LabeledFormField({
        label: $r('app.string.a11y_vm_memory_slider'),
        valueText: `${this.memory}MB`,
        bottomMargin: 16
      }) {
        Slider({
          value: this.memory,
          min: 1024,
          max: 32768,
          step: 1024
        })
          .accessibilityText($r('app.string.a11y_vm_memory_slider'))
          .accessibilityDescription(`${this.memory}MB`)
          .onChange((value: number) => { this.memory = value; })
      }
      
      LabeledFormField({
        label: $r('app.string.a11y_vm_cpu_slider'),
        valueText: `${this.cpuCount}`,
        bottomMargin: 16
      }) {
        Slider({
          value: this.cpuCount,
          min: 1,
          max: 16,
          step: 1
        })
          .accessibilityText($r('app.string.a11y_vm_cpu_slider'))
          .accessibilityDescription(`${this.cpuCount} 核`)
          .onChange((value: number) => { this.cpuCount = value; })
      }
      
      Row() {
        Button('取消')
          .attributeModifier(new MinTouchTargetModifier(STANDARD_TOUCH_TARGET, STANDARD_TOUCH_TARGET))
          .onClick(() => { this.onCancel(); })
          .layoutWeight(1)
          .margin({ right: 8 })
        Button('创建')
          .attributeModifier(new MinTouchTargetModifier(STANDARD_TOUCH_TARGET, STANDARD_TOUCH_TARGET))
          .onClick(() => {
            if (this.name.trim()) {
              const config: VMCreateConfig = {
                name: this.name,
                osType: this.osType,
                isoPath: this.isoPath,
                diskSize: this.diskSize,
                memory: this.memory,
                cpuCount: this.cpuCount
              };
              this.onConfirm(config);
            }
          })
          .layoutWeight(1)
          .margin({ left: 8 })
      }.width('100%')
    }
    .width('90%').padding(24).backgroundColor(Color.White).borderRadius(16)
  }
}