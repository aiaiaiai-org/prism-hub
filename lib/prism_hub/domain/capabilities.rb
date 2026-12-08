# © 2026 aiaiaiai · aiaiaiai.org

module PrismHub
  module Domain
    module Capabilities
      CHANNELS_READ = "channels:read".freeze
      PUBLICATIONS_VALIDATE = "publications:validate".freeze
      PUBLICATIONS_PUBLISH = "publications:publish".freeze
      ACTORS_RESOLVE = "actors:resolve".freeze
      ACTORS_ONBOARD = "actors:onboard".freeze
      BOT_INSTANCES_READ = "bot_instances:read".freeze
      BOT_INSTANCES_MANAGE = "bot_instances:manage".freeze
      ALERT_SUBSCRIPTIONS_READ = "alert_subscriptions:read".freeze
      ALERT_SUBSCRIPTIONS_MANAGE = "alert_subscriptions:manage".freeze

      TRADER_WATCH_DELIVER = "trader_watch:deliver".freeze
      DELIVERY_ENDPOINTS_MANAGE = "delivery_endpoints:manage".freeze
      RECORDS_WRITE = "records:write".freeze
      POSITION_EVENTS_READ = "position_events:read".freeze

      ALL = [
        TRADER_WATCH_DELIVER,
        DELIVERY_ENDPOINTS_MANAGE,
        RECORDS_WRITE,
        POSITION_EVENTS_READ,
        CHANNELS_READ,
        PUBLICATIONS_VALIDATE,
        PUBLICATIONS_PUBLISH,
        ACTORS_RESOLVE,
        ACTORS_ONBOARD,
        BOT_INSTANCES_READ,
        BOT_INSTANCES_MANAGE,
        ALERT_SUBSCRIPTIONS_READ,
        ALERT_SUBSCRIPTIONS_MANAGE
      ].freeze
    end
  end
end
