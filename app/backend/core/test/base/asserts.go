package base

import (
	"github.com/google/go-cmp/cmp"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/testing/protocmp"
)

// RequireProtoEQ fails the test when the two messages differ, and shows where.
func (s *Suite) RequireProtoEQ(expected, actual proto.Message) {
	s.T().Helper()

	if diff := cmp.Diff(expected, actual, protocmp.Transform()); diff != "" {
		s.T().Logf("proto messages not equal (-expected +actual):\n%s", diff)
		s.T().FailNow()
	}
}
