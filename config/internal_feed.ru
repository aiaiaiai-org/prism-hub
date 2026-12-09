# © 2026 aiaiaiai · aiaiaiai.org

require_relative "environment"

run PrismHub::Bootstrap.build_internal_feed(env: ENV, logger: Rails.logger)
