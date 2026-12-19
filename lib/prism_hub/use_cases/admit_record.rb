# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module UseCases
    # A client brings information into Prism, and later moves it on: it issues a record and gives it new
    # versions. The hub is the only way in. It stamps every version with who brought it, so a client
    # can neither claim to be another nor touch a record it did not issue, and it knows nothing about
    # what a kind means. Taking an offer is not here: that version is the hub's own. A client may read
    # back where one of its own records stands, so it keeps no copy of what it already gave Prism.
    class AdmitRecord
      CLIENT_VERSION_EVENTS = %w[superseded resolved expired retracted].freeze
      ORIGIN = /\A[a-z0-9][a-z0-9-]{0,56}\z/

      # Kinds the hub writes itself are not open to clients: a client that took a subject first
      # would leave the hub's own writer refused on it for good.
      def initialize(state:, reserved_kinds: [ObserveOkxPositions::KIND])
        @state = state
        @reserved_kinds = reserved_kinds.dup.freeze
      end

      def issue(context:, document:)
        by = origin!(context)
        require_keys!(document, %w[kind subject body], %w[keys offers])
        reserved!(document["kind"])
        record = @state.issue(
          kind: document["kind"], subject: document["subject"], by: by, body: document["body"],
          keys: document.fetch("keys", []), offers: document.fetch("offers", [])
        )
        view(record)
      end

      def revise(context:, document:)
        by = origin!(context)
        require_keys!(document, %w[kind subject expected event], %w[body keys offers])
        unless CLIENT_VERSION_EVENTS.include?(document["event"])
          raise InputError.new("hub.records.event.invalid", "a client may supersede, resolve, expire or retract a record")
        end

        reserved!(document["kind"])
        found = @state.find(kind: document["kind"], subject: document["subject"])
        # A record that is another client's is not found: nothing says it exists.
        raise StateRefusal.new("not_found", "no such record", status: 404) unless found && issued_by?(found, by)

        change = document.slice("body", "keys", "offers")
        appended = @state.append(id: found.fetch("id"), expected: document["expected"], event: document["event"], by: by, change: change)
        {"kind" => document["kind"], "subject" => document["subject"], "version" => appended.dig("version", "number")}
      end

      # The current standing of one of the caller's own records: version, status, body, keys and open
      # offers. Another client's record, like a missing one, is not found.
      def read(context:, document:)
        by = origin!(context)
        require_keys!(document, %w[kind subject], [])
        found = @state.find(kind: document["kind"], subject: document["subject"])
        raise StateRefusal.new("not_found", "no such record", status: 404) unless found && issued_by?(found, by)

        view(found).merge("body" => found.dig("current", "body"), "keys" => found.dig("current", "keys"))
      end

      private

      def origin!(context)
        unless context.allows_capability?(Domain::Capabilities::RECORDS_WRITE)
          raise AuthorisationError.new("hub.records.denied", "this client may not write records")
        end
        by = "client-#{context.principal_id}"
        return by if ORIGIN.match?(by)

        raise AuthorisationError.new("hub.records.denied", "this client cannot be named as the source of a record")
      end

      def require_keys!(document, required, optional)
        unless document.is_a?(Hash) && (required - document.keys).empty? && (document.keys - required - optional).empty?
          raise InputError.new("hub.records.request.invalid", "expected #{required.join(", ")} and optionally #{optional.join(", ")}")
        end
      end

      def reserved!(kind)
        return unless @reserved_kinds.include?(kind)

        raise AuthorisationError.new("hub.records.kind.reserved", "this kind of record is written by the hub only")
      end

      def issued_by?(found, by)
        found.dig("record", "versions", 0, "by") == by
      end

      def view(record)
        {"kind" => record.dig("record", "kind"), "subject" => record.dig("record", "subject"),
         "version" => record.dig("current", "version"), "status" => record.dig("current", "status"),
         "offers" => record.dig("current", "offers")}
      end
    end
  end
end
