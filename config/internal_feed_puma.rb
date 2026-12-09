# © 2026 aiaiaiai · aiaiaiai.org

# A second, separate listener. It must never share the port the public edge routes to.
port = Integer(ENV.fetch("PRISM_INTERNAL_FEED_PORT"))
abort "PRISM_INTERNAL_FEED_PORT must differ from PORT" if port == Integer(ENV.fetch("PORT", 3000))

threads 2, 2
bind "tcp://0.0.0.0:#{port}"
environment ENV.fetch("RAILS_ENV", "development")
