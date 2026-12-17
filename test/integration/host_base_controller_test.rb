# frozen_string_literal: true

require 'test_helper'
require 'open3'
require 'tmpdir'

# base_controller_class is read once, when DashboardController loads, so a page
# under a host's controller needs a process of its own to render in.
class HostBaseControllerTest < ActiveSupport::TestCase
  SCRIPT = <<~RUBY
    require 'test_helper'
    Ideasbugs.config.base_controller_class = 'HostAdminBaseController'
    Ideasbugs::FeedbacksController

    class HostedDashboardTest < ActionDispatch::IntegrationTest
      test 'every page renders under the host controller' do
        Ideasbugs.config.authorize_admin = ->(_request) { true }
        feedback = Ideasbugs::Feedback.create!(kind: 'bug', message: 'It broke')

        ['/feedback/dashboard/feedbacks', "/feedback/dashboard/feedbacks/\#{feedback.id}",
         "/feedback/feedbacks/\#{feedback.id}", '/feedback'].each do |path|
          get path
          assert_response :ok, path
        end
        assert_includes response.body, 'data-host-admin-layout'
        assert_includes response.body, 'data-ideasbugs-dashboard'
        assert_equal HostAdminBaseController, Ideasbugs::DashboardController.superclass
      end
    end
  RUBY

  test 'the dashboard renders when it inherits a host base controller' do
    root = File.expand_path('../..', __dir__)
    # A database of its own: test_helper recreates the tables, which would pull
    # them out from under the tests in this process.
    Dir.mktmpdir do |dir|
      output, status = Open3.capture2e({ 'DATABASE_URL' => "sqlite3:#{dir}/test.sqlite3" }, Gem.ruby,
                                       "-I#{root}/test", "-I#{root}/lib", '-e', SCRIPT, chdir: root)

      assert_predicate status, :success?, output
    end
  end
end
