# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Interfaces
    module Http
      # PUT registers or replaces one of the caller's publication rules; GET reads them and the profiles
      # people permitted.
      class PublicationRulesEndpoint
        def initialize(manage_publication_rules:, request_body:)
          @manage = manage_publication_rules
          @request_body = request_body
        end

        def call(request, authorisation_context:)
          return JsonResponse.call(200, @manage.list(context: authorisation_context)) if request.get?

          rule = @manage.save(context: authorisation_context, document: @request_body.parse(request))
          JsonResponse.call(200, {"rule" => rule})
        end
      end
    end
  end
end
