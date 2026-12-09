#include <stdint.h>

int main() {
  volatile int32_t acc = 0;
  for (int i = 0; i < 8; i++) {
    acc = i * 3;
  }
  if (acc == 108) {
    acc = acc >> 2;
  } else {
    acc = -40 >> 3;
  }

  int8_t rs2 = 2;
  uint32_t noop = 4;
  noop = noop >> 3;
  noop = noop - rs2;
  noop = noop ^ rs2;
  noop = noop | rs2;
  noop = noop & rs2;

  if (noop == 0) {
    acc = 0;
  };

  if (noop != 0) {
    acc = 108;
  };

  return 0;
}
