package config

import (
	"fmt"
	"os"

	"github.com/caarlos0/env/v11"
	"github.com/go-playground/validator/v10"
	"go.yaml.in/yaml/v3"
)

var validate = validator.New(validator.WithRequiredStructEnabled())

type AppConfig struct {
	GRPC      GRPC      `yaml:"grpc" envPrefix:"GRPC_"`
	Mongo     Mongo     `yaml:"mongo" envPrefix:"MONGO_"`
	Face      Face      `yaml:"face" envPrefix:"FACE_"`
	JCC       JCC       `yaml:"jcc" envPrefix:"JCC_"`
	Merchant  Merchant  `yaml:"merchant" envPrefix:"MERCHANT_"`
	Customer  Customer  `yaml:"customer" envPrefix:"CUSTOMER_"`
	Enrolment Enrolment `yaml:"enrolment" envPrefix:"ENROLMENT_"`
	Decision  Decision  `yaml:"decision" envPrefix:"DECISION_"`
}

type GRPC struct {
	// Addr is the host:port the gRPC server listens on.
	Addr string `yaml:"addr" env:"ADDR" validate:"required"`
}

type Mongo struct {
	// URI is the connection string. It holds the password: keep it in the environment, not in a file.
	URI      string `yaml:"uri" env:"URI" validate:"required"`
	Database string `yaml:"database" env:"DATABASE" validate:"required"`
}

type Face struct {
	// Addr is the host:port of the face service.
	Addr string `yaml:"addr" env:"ADDR" validate:"required"`
}

// JCC is the acquirer: the gateway that charges and refunds the customers' cards.
type JCC struct {
	// URL is the base of the REST API, e.g. https://gateway-test.jcc.com.cy/payment/rest.
	URL string `yaml:"url" env:"URL" validate:"required,url"`
	// Username and Password are the API account, the one with the -api postfix.
	// Keep the password in the environment, not in a file.
	Username string `yaml:"username" env:"USERNAME" validate:"required"`
	Password string `yaml:"password" env:"PASSWORD" validate:"required"`
}

type Merchant struct {
	// Tokens maps a bearer token to its merchant id, until sign-in is designed (tech 0015).
	// In the environment: MERCHANT_TOKENS=token:merchant,token:merchant.
	Tokens map[string]string `yaml:"tokens" env:"TOKENS" validate:"dive,keys,required,endkeys,required"`
}

type Customer struct {
	// Tokens maps a bearer token to its customer id, a MongoDB ObjectID in hex, until sign-in
	// is designed (tech 0018). In the environment: CUSTOMER_TOKENS=token:customer,token:customer.
	Tokens map[string]string `yaml:"tokens" env:"TOKENS" validate:"dive,keys,required,endkeys,mongodb"`
}

type Enrolment struct {
	// IDKeySecret keys the HMAC that stands for an ID document's number in the database
	// (product decision 0003). Keep it in the environment, not in a file, and never change it:
	// a new secret lets every document open a second account.
	IDKeySecret string `yaml:"id_key_secret" env:"ID_KEY_SECRET" validate:"min=32"`
	// MinIDMatch is T_id: the selfie is the person on the ID photo at or above it. Cosine
	// similarity, calibrated like the thresholds of Decision.
	MinIDMatch float32 `yaml:"min_id_match" env:"MIN_ID_MATCH" validate:"gt=0,lte=1"`
}

// Decision holds the thresholds of the payment decision. They are calibrated on our own
// camera and lighting, never copied from papers. Face scores are cosine similarity.
type Decision struct {
	MinLiveness float32 `yaml:"min_liveness" env:"MIN_LIVENESS" validate:"gt=0,lte=1"`
	MinDepth    float32 `yaml:"min_depth" env:"MIN_DEPTH" validate:"gt=0,lte=1"`
	// Accept is T_accept: at or above it, and MinMargin ahead of the runner-up, the face alone is enough.
	Accept float32 `yaml:"accept" env:"ACCEPT" validate:"gt=0,lte=1,gtefield=Reject"`
	// Reject is T_reject: below it the payment is declined.
	Reject    float32 `yaml:"reject" env:"REJECT" validate:"gt=0,lte=1"`
	MinMargin float32 `yaml:"min_margin" env:"MIN_MARGIN" validate:"gt=0,lte=1"`
	// FaceOnlyLimitMinor is the largest amount paid by face alone; above it the payer confirms on their phone.
	FaceOnlyLimitMinor int64 `yaml:"face_only_limit_minor" env:"FACE_ONLY_LIMIT_MINOR" validate:"gt=0"`
}

// New reads the YAML file named by CONFIG_PATH, when set, then lets environment
// variables override it: a container is configured by its environment alone.
func New() (*AppConfig, error) {
	var cfg AppConfig

	if path := os.Getenv("CONFIG_PATH"); path != "" {
		data, err := os.ReadFile(path) //nolint:gosec // the path comes from our own environment
		if err != nil {
			return nil, fmt.Errorf("read config: %w", err)
		}

		if err = yaml.Unmarshal(data, &cfg); err != nil {
			return nil, fmt.Errorf("parse config %s: %w", path, err)
		}
	}

	if err := env.Parse(&cfg); err != nil {
		return nil, fmt.Errorf("read config from environment: %w", err)
	}

	if err := validate.Struct(&cfg); err != nil {
		return nil, fmt.Errorf("invalid config: %w", err)
	}

	return &cfg, nil
}
