# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Interfaces
    module Http
      # POST /api/v1/records issues a record; POST /api/v1/records/revise gives one of the caller's
      # own records a new version.
      class RecordEndpoint
        def initialize(admit_record:, operation:, request_body:)
          @admit = admit_record
          @operation = operation
          @request_body = request_body
        end

        def call(request, authorisation_context:)
          document = @request_body.parse(request)
          result = @admit.public_send(@operation, context: authorisation_context, document: document)
          JsonResponse.call(200, result)
        end
      end
    end
  end
end
