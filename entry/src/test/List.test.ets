import localUnitTest from './LocalUnit.test';
import vncKeyboardControllerTest from './VncKeyboardController.test';

export default function testsuite() {
  localUnitTest();
  vncKeyboardControllerTest();
}