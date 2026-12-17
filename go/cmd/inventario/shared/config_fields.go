package shared

import (
	"errors"
	"fmt"
	"net/url"
	"os"
	"reflect"
	"strconv"
	"strings"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/ilyakaznacheev/cleanenv"
)

// configField is a field of a section that holds one value, with the
// environment variables that can set it.
type configField struct {
	value    reflect.Value
	field    reflect.StructField
	envNames []string
}

// leafStructs are the struct types cleanenv parses as one value rather than
// as a nested group of fields.
var leafStructs = map[reflect.Type]bool{
	reflect.TypeFor[time.Time](): true,
	reflect.TypeFor[url.URL]():   true,
}

// configFields lists the fields of the struct v that hold a value, walking it
// the way cleanenv does: a nested struct adds its env-prefix tag to the
// prefix of its fields' environment variables.
func configFields(v reflect.Value, prefix string) []configField {
	var fields []configField
	for i := range v.NumField() {
		sf := v.Type().Field(i)
		fv := v.Field(i)
		if fv.Kind() == reflect.Struct && !leafStructs[fv.Type()] {
			if fv.CanInterface() {
				fields = append(fields, configFields(fv, prefix+sf.Tag.Get("env-prefix"))...)
			}
			continue
		}
		if !fv.CanSet() {
			continue
		}
		var names []string
		if env := sf.Tag.Get("env"); env != "" {
			for name := range strings.SplitSeq(env, ",") {
				names = append(names, prefix+name)
			}
		}
		fields = append(fields, configField{value: fv, field: sf, envNames: names})
	}
	return fields
}

// applyDefaults sets every field that has an env-default tag to that value.
func applyDefaults(fields []configField) error {
	var errs []error
	for _, f := range fields {
		def, ok := f.field.Tag.Lookup("env-default")
		if !ok {
			continue
		}
		v, err := cleanenvParse(f, "env-default:"+strconv.Quote(def))
		if err != nil {
			errs = append(errs, errxtrace.Wrap("the default of "+f.field.Name, err))
			continue
		}
		f.value.Set(v)
	}
	return errors.Join(errs...)
}

// applyEnv sets every field whose environment variable is set from that
// variable. An empty variable sets a text field to the empty string; for a
// field of any other kind (a number, a bool, a duration), and for a text field
// tagged env-empty:"unset" such as a duration held as text, it counts as
// unset, since deploy templates render a value nobody gave as an empty string.
func applyEnv(fields []configField) error {
	var errs []error
	for _, f := range fields {
		name, ok := envSource(f)
		if !ok {
			continue
		}
		v, err := cleanenvParse(f, "env:"+strconv.Quote(name))
		if err != nil {
			// cleanenv names the struct field and the variable; the variable
			// is what an operator can find and fix.
			msg := strings.TrimPrefix(err.Error(), fmt.Sprintf("parsing field %s env %s: ", f.field.Name, name))
			errs = append(errs, fmt.Errorf("environment variable %s: %s", name, msg))
			continue
		}
		f.value.Set(v)
	}
	return errors.Join(errs...)
}

// envSource returns the variable that sets the field f: the first of its
// variables that is set, skipping the ones set to an empty string unless f is
// a text field without env-empty:"unset".
func envSource(f configField) (string, bool) {
	emptyIsValue := f.field.Type.Kind() == reflect.String && f.field.Tag.Get("env-empty") != "unset"
	for _, name := range f.envNames {
		if v, ok := os.LookupEnv(name); ok && (v != "" || emptyIsValue) {
			return name, true
		}
	}
	return "", false
}

// cleanenvParse returns the value cleanenv reads for the field f from tag, an
// env tag naming one set variable or an env-default tag. cleanenv parses the
// value, so a variable and a default accept the same text as when cleanenv
// read the whole section.
func cleanenvParse(f configField, tag string) (reflect.Value, error) {
	for _, key := range []string{"env-separator", "env-layout"} {
		if v, ok := f.field.Tag.Lookup(key); ok {
			tag += " " + key + ":" + strconv.Quote(v)
		}
	}
	holder := reflect.New(reflect.StructOf([]reflect.StructField{{
		Name: f.field.Name,
		Type: f.field.Type,
		Tag:  reflect.StructTag(tag),
	}}))
	if err := cleanenv.ReadEnv(holder.Interface()); err != nil {
		return reflect.Value{}, err
	}
	return holder.Elem().Field(0), nil
}
