package config

import "testing"

func TestWhenMocksAreAllowedAndWhetherOTPSignsUp(t *testing.T) {
	load := func(extra map[string]string) Config {
		env := map[string]string{"DATABASE_URL": "x", "JWT_SECRET": "0123456789abcdef0123456789abcdef"}
		for k, v := range extra {
			env[k] = v
		}
		cfg, err := Load(func(k string) (string, bool) { v, ok := env[k]; return v, ok })
		if err != nil {
			t.Fatal(err)
		}
		return cfg
	}
	cases := []struct {
		env           map[string]string
		mocks, signup bool
	}{
		{nil, false, true},
		{map[string]string{"ALLOW_MOCK_SERVICES": "true"}, true, true},
		{map[string]string{"DEV_MODE": "true"}, true, true},
		// A DEV_MODE server somebody else can reach needs the explicit flag.
		{map[string]string{"DEV_MODE": "true", "DEV_OTP_LOG_ONLY": "true"}, false, true},
		{map[string]string{"OTP_SIGNUP": "false"}, false, false},
		{map[string]string{"OTP_SIGNUP": "false", "DEV_MODE": "true"}, true, true},
	}
	for _, c := range cases {
		cfg := load(c.env)
		if cfg.MocksAllowed() != c.mocks || cfg.OTPSignupOpen() != c.signup {
			t.Errorf("%v: mocks %v signup %v", c.env, cfg.MocksAllowed(), cfg.OTPSignupOpen())
		}
	}
}
