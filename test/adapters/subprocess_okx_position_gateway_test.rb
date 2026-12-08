# © 2026 aiaiaiai · aiaiaiai.org

require_relative "../test_helper"

class SubprocessOkxPositionGatewayTest < Minitest::Test
  CODE = "B43249AE7107E26C"
  Result = PrismHub::Adapters::ProcessRunner::Result

  def gateway(result)
    PrismHub::Adapters::SubprocessOkxPositionGateway.new(
      command: ["prism-signal-okx"], runner_factory: ->(**options) {
        assert_equal ["prism-signal-okx", CODE, "current"], options.fetch(:command)
        ->(input) {
          assert_equal "", input
          result
        }
      }
    )
  end

  def test_page_is_read_from_stdout
    page = {"schema" => "prism-signal.okx-position-page.v1", "rows" => []}
    assert_equal page, gateway(Result.new(stdout: JSON.generate(page), exit_status: 0)).poll(trader: CODE, kind: "current")
  end

  def test_failed_reads_never_become_empty_pages
    [Result.new(stdout: "{}", exit_status: 75),
      Result.new(stdout: "{}", exit_status: 0, timed_out: true),
      Result.new(stdout: "{}", exit_status: 0, stdout_too_large: true),
      Result.new(stdout: "not JSON", exit_status: 0)].each do |result|
      assert_raises(PrismHub::ExecutionUnavailableError) { gateway(result).poll(trader: CODE, kind: "current") }
    end
  end

  def test_the_collectors_exit_names_what_the_scheduler_can_do
    {65 => "hub.okx.collector.untrusted", 69 => "hub.okx.collector.refused", 75 => "hub.okx.collector.retry_later",
     1 => "hub.okx.collector.failed"}.each do |status, code|
      error = assert_raises(PrismHub::ExecutionUnavailableError) { gateway(Result.new(stdout: "", exit_status: status)).poll(trader: CODE, kind: "current") }
      assert_equal code, error.code
    end
  end
end
