require "test_helper"
require "timeout"

class AuthenticationMethodTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "two concurrent email redemptions can merge the same accounts" do
    target = User.create!
    source = User.create!
    methods = %w[first second].map do |name|
      AuthenticationMethod.create!(provider: "email", identifier: "#{name}@example.test", user: source)
    end
    tokens = methods.map { |method| [method.issue_token!, method.token_digest] }
    pids = Queue.new
    threads = []
    target.with_lock do
      tokens.each do |token, digest|
        threads << Thread.new do
          AuthenticationMethod.connection_pool.with_connection do |connection|
            pids << connection.raw_connection.backend_pid
            AuthenticationMethod.redeem(token, link_to: target, link_token: digest)
          end
        end
      end
      # Release the user lock only after both transactions are waiting for it.
      Timeout.timeout(10) do
        ids = threads.map { pids.pop }.join(",")
        sql = "SELECT count(*) FROM pg_stat_activity WHERE pid IN (#{ids}) AND wait_event_type = 'Lock'"
        User.with_connection do |connection|
          until connection.select_value(sql) == 2
            connection.execute("SELECT pg_stat_clear_snapshot()")
            sleep 0.01
          end
        end
      end
    end
    assert_equal [target, target], threads.map(&:value)
    assert_not User.exists?(source.id)
    assert_equal methods.map(&:id).sort, target.authentication_method_ids.sort
    assert target.authentication_methods.all? { |method| method.token_digest.nil? }
  ensure
    threads&.each(&:join)
    User.where(id: [target&.id, source&.id]).destroy_all
  end
end
