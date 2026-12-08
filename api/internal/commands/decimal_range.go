package commands

import "github.com/shopspring/decimal"

// MaxDecimalExponent bounds the exponent of every decimal the server accepts
// from outside: a request body, or an AI response read into a receipt command.
//
// decimal.NewFromString and Decimal.UnmarshalJSON accept exponent form, so
// "1e100000000" decodes cheaply into {value: 1, exp: 100000000}. Anything that
// then rescales it (String, which JSON encoding and GORM's Value call, a
// comparison with a value of another exponent, Round, Truncate) builds a power
// of ten that many digits long: minutes of CPU and hundreds of MB per value.
// Zero is no exception: "0e100000000" rescales the same way.
//
// The bound is far past anything money needs, and matches the custom-field
// filter's currency exponent bound. Check it with DecimalExponentInRange before
// any comparison: the comparison is itself the slow part.
const MaxDecimalExponent = 32

const decimalOutOfRangeMessage = "Number is out of range"

// DecimalExponentInRange reports whether value's exponent is within
// ±MaxDecimalExponent. It reads only the exponent, so it is safe on any value.
func DecimalExponentInRange(value decimal.Decimal) bool {
	exponent := value.Exponent()
	return exponent <= MaxDecimalExponent && exponent >= -MaxDecimalExponent
}
