# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Ports
    # The operational state of Prism: records that are never rewritten, only given new versions.
    # Every call returns the service's own answer as a Hash; a refusal is raised as StateRefusal with the
    # service's error name, and an unreachable service as StateUnavailableError.
    class StateGateway
      def issue(kind:, subject:, by:, body:, keys:, offers:)
        raise NotImplementedError
      end

      def find(kind:, subject:)
        raise NotImplementedError
      end

      def changes(after:, limit:)
        raise NotImplementedError
      end

      def read_version(id:, number:)
        raise NotImplementedError
      end

      def append(id:, expected:, event:, by:, change: {})
        raise NotImplementedError
      end
    end
  end
end
