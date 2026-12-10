import { describe, beforeAll, beforeEach, afterEach, afterAll, it, expect } from '@ohos/hypium';
import { ConsoleOutputController, stripAnsiCodes } from '../main/ets/utils/ConsoleOutputBuffer';

export default function localUnitTest() {
  describe('localUnitTest', () => {
    // Defines a test suite. Two parameters are supported: test suite name and test suite function.
    beforeAll(() => {
      // Presets an action, which is performed only once before all test cases of the test suite start.
      // This API supports only one parameter: preset action function.
    });
    beforeEach(() => {
      // Presets an action, which is performed before each unit test case starts.
      // The number of execution times is the same as the number of test cases defined by **it**.
      // This API supports only one parameter: preset action function.
    });
    afterEach(() => {
      // Presets a clear action, which is performed after each unit test case ends.
      // The number of execution times is the same as the number of test cases defined by **it**.
      // This API supports only one parameter: clear action function.
    });
    afterAll(() => {
      // Presets a clear action, which is performed after all test cases of the test suite end.
      // This API supports only one parameter: clear action function.
    });
    it('assertContain', 0, () => {
      // Defines a test case. This API supports three parameters: test case name, filter parameter, and test case function.
      let a = 'abc';
      let b = 'b';
      // Defines a variety of assertion methods, which are used to declare expected boolean conditions.
      expect(a).assertContain(b);
      expect(a).assertEqual(a);
    });

    it('consoleBufferStripsAnsiAndPreservesOrder', 0, () => {
      expect(stripAnsiCodes('\x1b[32mOK\x1b[0m \x1b[1;31mERR\x1b[0m')).assertEqual('OK ERR');
      const controller = new ConsoleOutputController(1000, 16);
      controller.appendLine('\x1b[32mBanner\x1b[0m');
      controller.appendLine('');
      controller.appendChunk('hel');
      controller.flushNow();
      expect(controller.dataSource.totalCount()).assertEqual(3);
      expect(controller.dataSource.getData(2).text).assertEqual('hel');
      controller.appendChunk('lo\nworld\n');
      controller.flushNow();
      expect(controller.dataSource.totalCount()).assertEqual(4);
      expect(controller.dataSource.getData(0).text).assertEqual('Banner');
      expect(controller.dataSource.getData(1).text).assertEqual('');
      expect(controller.dataSource.getData(2).text).assertEqual('hello');
      expect(controller.dataSource.getData(3).text).assertEqual('world');
      controller.deactivate();
    });

    it('consoleBufferCapsAt1000CoalescesClearsAndRejectsPostUnmount', 0, () => {
      let flushCount = 0;
      const controller = new ConsoleOutputController(1000, 16, (): void => { flushCount++; });
      for (let i = 0; i < 1200; i++) {
        controller.appendChunk(`\x1b[32mline-${i}\x1b[0m\n`);
      }
      controller.flushNow();
      expect(flushCount).assertEqual(1);
      expect(controller.dataSource.totalCount()).assertEqual(1000);
      expect(controller.dataSource.getData(0).text).assertEqual('line-200');
      expect(controller.dataSource.getData(999).text).assertEqual('line-1199');

      controller.clear();
      expect(controller.dataSource.totalCount()).assertEqual(0);

      controller.deactivate();
      controller.appendChunk('late-after-unmount\n');
      controller.flushNow();
      expect(controller.dataSource.totalCount()).assertEqual(0);
    });
  });
}