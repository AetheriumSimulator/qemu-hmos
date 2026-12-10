import type { VMCreateConfig } from '../types/legacy_vmcreate';
import { AccessibilityAnnouncer } from '../utils/AccessibilityAnnouncer';
import { FormFieldError } from './FormFieldError';

@Component
export struct VMCreateDialog {
  @State name: string = '';
  @State nameError: string = '';
  @State osType: string = 'windows';
  @State isoPath: string = '';
  @State diskSize: number = 64;
  @State memory: number = 6144;
  @State cpuCount: number = 4;

  private announcer: AccessibilityAnnouncer = AccessibilityAnnouncer.getInstance();
  
  onConfirm: (config: VMCreateConfig) => void = () => {};
  onCancel: () => void = () => {};

  build() {
    Column() {
      Text('创建虚拟机')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .margin({ bottom: 20 })
      
      Row({ space: 4 }) {
        Text('虚拟机名称')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#1A1A1A')
        Text('*')
          .fontSize(14)
          .fontColor('#B71C1C')
          .accessibilityLevel('no')
        Text('（必填）')
          .fontSize(12)
          .fontColor('#555555')
      }
      .width('100%')
      .margin({ bottom: 6 })

      TextInput({ text: this.name, placeholder: '请输入虚拟机名称（必填）' })
        .onChange((value: string) => {
          this.name = value;
          if (this.nameError.length > 0 && value.trim().length > 0) {
            this.nameError = '';
          }
        })
        .border({
          width: this.nameError.length > 0 ? 1.5 : 0,
          color: '#B71C1C'
        })
        .accessibilityText('虚拟机名称，必填')
        .accessibilityDescription(this.nameError.length > 0 ? `错误：${this.nameError}` : '请输入虚拟机名称')
        .margin({ bottom: this.nameError.length > 0 ? 6 : 16 })

      if (this.nameError.length > 0) {
        Column() {
          FormFieldError({ message: this.nameError, fieldName: '虚拟机名称' })
        }
        .width('100%')
        .margin({ bottom: 16 })
      }
      
      Row() {
        Text('操作系统:').fontSize(16).width(80)
        Select([
          { value: 'windows' },
          { value: 'linux' }
        ])
          .onSelect((index: number) => { 
            this.osType = index === 0 ? 'windows' : 'linux'; 
          })
      }.width('100%').margin({ bottom: 16 })
      
      TextInput({ placeholder: 'ISO镜像路径（可选）' })
        .onChange((value: string) => { this.isoPath = value; })
        .margin({ bottom: 16 })
      
      Row() {
        Text('磁盘大小:').fontSize(16).width(80)
        Text(`${this.diskSize}GB`).fontSize(14).width(60)
      }.width('100%').margin({ bottom: 16 })
      
      Slider({
        value: this.diskSize,
        min: 10,
        max: 500,
        step: 10
      })
        .onChange((value: number) => { this.diskSize = value; })
        .margin({ bottom: 16 })
      
      Row() {
        Text('内存:').fontSize(16).width(80)
        Text(`${this.memory}MB`).fontSize(14).width(80)
      }.width('100%').margin({ bottom: 16 })
      
      Slider({
        value: this.memory,
        min: 1024,
        max: 32768,
        step: 1024
      })
        .onChange((value: number) => { this.memory = value; })
        .margin({ bottom: 16 })
      
      Row() {
        Text('CPU核心:').fontSize(16).width(80)
        Text(`${this.cpuCount}`).fontSize(14).width(40)
      }.width('100%').margin({ bottom: 16 })
      
      Slider({
        value: this.cpuCount,
        min: 1,
        max: 16,
        step: 1
      })
        .onChange((value: number) => { this.cpuCount = value; })
        .margin({ bottom: 16 })
      
      Row() {
        Button('取消').onClick(() => { this.onCancel(); }).layoutWeight(1).margin({ right: 8 })
        Button('创建')
          .onClick(() => {
            if (this.name.trim()) {
              this.nameError = '';
              const config: VMCreateConfig = {
                name: this.name.trim(),
                osType: this.osType,
                isoPath: this.isoPath,
                diskSize: this.diskSize,
                memory: this.memory,
                cpuCount: this.cpuCount
              };
              this.onConfirm(config);
            } else {
              this.nameError = '请输入虚拟机名称';
              this.announcer.announceAssertive('虚拟机名称错误：请输入虚拟机名称');
            }
          }).layoutWeight(1).margin({ left: 8 })
      }.width('100%')
    }
    .width('90%').padding(24).backgroundColor(Color.White).borderRadius(16)
  }
}