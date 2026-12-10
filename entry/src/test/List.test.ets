import localUnitTest from './LocalUnit.test';
import commandPaletteTest from './CommandPalette.test';

export default function testsuite() {
  localUnitTest();
  commandPaletteTest();
}