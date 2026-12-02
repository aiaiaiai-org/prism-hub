# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module UseCases
    # A person takes an offer a record carries. The client that issued the record reports it, naming
    # the person only by an opaque reference of its own; the version this adds belongs to the hub,
    # so no client can make one look like another's. It changes nothing but the record's history:
    # what the action means is the client's business.
    class ActOnRecord
      HUB = "prism-hub".freeze
      OFFER = /\A[a-z][a-z0-9_]{0,31}\z/
      ACTOR = /\A[!-~]{1,128}\z/
      FIELDS = %w[kind subject offer actor].freeze

      def initialize(state:)
        @state = state
      end

      def call(context:, document:)
        by = origin!(context)
        shape!(document)
        found = @state.find(kind: document["kind"], subject: document["subject"])
        # A record another client issued is not found: nothing says it exists.
        raise StateRefusal.new("not_found", "no such record", status: 404) unless found && found.dig("record", "versions", 0, "by") == by

        appended = @state.append(
          id: found.fetch("id"), expected: found.dig("current", "version"), event: "acted", by: HUB,
          change: {"action" => {"offer" => document["offer"], "actor" => document["actor"]}}
        )
        {"kind" => document["kind"], "subject" => document["subject"], "version" => appended.dig("version", "number")}
      end

      private

      def origin!(context)
        unless context.allows_capability?(Domain::Capabilities::RECORDS_WRITE)
          raise AuthorisationError.new("hub.records.denied", "this client may not write records")
        end
        by = "client-#{context.principal_id}"
        return by if AdmitRecord::ORIGIN.match?(by)

        raise AuthorisationError.new("hub.records.denied", "this client cannot be named as the source of a record")
      end

      def shape!(document)
        valid = document.is_a?(Hash) && document.keys.sort == FIELDS.sort && document.values_at("kind", "subject").all?(String) &&
          OFFER.match?(document["offer"].to_s) && ACTOR.match?(document["actor"].to_s)
        raise InputError.new("hub.records.request.invalid", "expected #{FIELDS.join(", ")}") unless valid
      end
    end
  end
end
