// Package config embeds the radio preset configuration into the bridge binary.
package config

import _ "embed"

// PresetsJSON is the content of presets.json.
//
//go:embed presets.json
var PresetsJSON []byte
