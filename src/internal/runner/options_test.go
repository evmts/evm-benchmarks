package runner

import (
	"bytes"
	"testing"
)

func TestDecode(t *testing.T) {
	for _, input := range []string{"0x0042", "0X0042", "0042"} {
		got, err := Decode(input)
		if err != nil || !bytes.Equal(got, []byte{0, 0x42}) {
			t.Fatalf("Decode(%q) = %x, %v", input, got, err)
		}
	}
	for _, input := range []string{"0x0", "0xxx", "0x0X00"} {
		if _, err := Decode(input); err == nil {
			t.Errorf("accepted invalid input %q", input)
		}
	}
}
