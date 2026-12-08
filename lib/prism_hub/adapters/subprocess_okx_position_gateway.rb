# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Adapters
    # The collector is read-only and stateless. Its failures never become empty
    # pages. The use case validates the page and applies it to operational state.
    class SubprocessOkxPositionGateway
      # What the collector's exit says a scheduler can do (prism-signal-okx): stop reading the
      # trader, read again later, or distrust this page. Anything else is a plain failure.
      EXITS = {
        65 => "hub.okx.collector.untrusted",
        69 => "hub.okx.collector.refused",
        75 => "hub.okx.collector.retry_later"
      }.freeze
      def initialize(command:, runner_factory: ProcessRunner.method(:new))
        @command = command.freeze
        @runner_factory = runner_factory
      end

      def poll(trader:, kind:)
        unless trader.is_a?(String) && UseCases::ObserveOkxPositions::TRADER.match?(trader) && %w[current history].include?(kind)
          raise InputError.new("hub.okx.request.invalid", "invalid trader or page kind")
        end

        result = @runner_factory.call(
          command: @command + [trader, kind], environment: {}, timeout_seconds: 20,
          max_stdout_bytes: 1_100_000, max_stderr_bytes: 65_536
        ).call("")
        if result.timed_out || result.stdout_too_large || result.stderr_too_large
          raise ExecutionUnavailableError.new("hub.okx.collector.incomplete", "OKX collector did not return a bounded page")
        end
        unless result.exit_status == 0
          code = EXITS.fetch(result.exit_status, "hub.okx.collector.failed")
          raise ExecutionUnavailableError.new(code, "OKX collector failed", details: {"exit_status" => result.exit_status})
        end

        JSON.parse(result.stdout)
      rescue ProcessRunner::StartError, JSON::ParserError
        raise ExecutionUnavailableError.new("hub.okx.collector.unavailable", "OKX collector did not return JSON")
      end
    end
  end
end
