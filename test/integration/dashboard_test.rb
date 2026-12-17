# frozen_string_literal: true

require 'test_helper'

class DashboardTest < ActionDispatch::IntegrationTest
  def create_feedback(**attrs)
    Ideasbugs::Feedback.create!({ kind: 'bug', message: 'It broke' }.merge(attrs))
  end

  def create_feedback_with_screenshot(**attrs)
    create_feedback(**attrs).tap do |feedback|
      feedback.screenshots.attach(
        io: File.open(file_fixture('tiny.png')),
        filename: 'tiny.png',
        content_type: 'image/png'
      )
    end
  end

  # The block dashboard.js reads, parsed.
  def dashboard_config
    JSON.parse(css_select('script[data-ideasbugs-dashboard]').first.text)
  end

  def authorize_admin!
    Ideasbugs.config.authorize_admin = ->(_request) { true }
  end

  # --- not authorized (the default outside development) ---------------------

  test 'forbids the index by default' do
    get '/feedback'

    assert_response :forbidden
  end

  test 'forbids updates by default' do
    feedback = create_feedback

    patch "/feedback/dashboard/feedbacks/#{feedback.id}", params: { feedback: { status: 'resolved' } }

    assert_response :forbidden
    assert_equal 'open', feedback.reload.status
  end

  test 'forbids screenshots by default' do
    feedback = create_feedback_with_screenshot

    get "/feedback/feedbacks/#{feedback.id}/screenshots/#{feedback.screenshots.first.id}"

    assert_response :forbidden
  end

  # --- authorized ------------------------------------------------------------

  test 'the index is a shell that dashboard.js fills' do
    authorize_admin!
    create_feedback(message: 'Only in the JSON')

    get '/feedback', params: { feedback_id: 1, status: 'resolved' }

    assert_response :ok
    assert_select '#ib-inbox:empty'
    assert_select 'script[src^="/feedback/dashboard.js?v="][nonce]'
    assert_equal 'index', dashboard_config['mode']
    assert_equal '/feedback/dashboard', dashboard_config['api']
    assert_equal '/feedback', dashboard_config['index_path']
    assert_equal 'In review', dashboard_config.dig('strings', 'statuses', 'in_review')
    assert_predicate dashboard_config['csrf_token'], :present?
    assert_not_includes response.body, 'Only in the JSON'
  end

  test 'a label cannot close the config block early' do
    authorize_admin!
    I18n.backend.eager_load! # or loading the files later would undo the override
    I18n.backend.store_translations(:en, ideasbugs: { dashboard: { empty: '</script><b>' } })

    get '/feedback'

    assert_equal '</script><b>', dashboard_config.dig('strings', 'empty')
    assert_not_includes response.body, '</script><b>'
  ensure
    I18n.reload!
  end

  test 'one feedback has a page of its own, and an unknown one is a 404' do
    authorize_admin!
    feedback = create_feedback

    get "/feedback/feedbacks/#{feedback.id}"

    assert_response :ok
    assert_includes response.body, 'ib-show"'
    assert_equal 'show', dashboard_config['mode']
    assert_equal feedback.id, dashboard_config['record_id']

    get '/feedback/feedbacks/0'

    assert_response :not_found
  end

  test 'serves the dashboard script as a same-origin static asset' do
    get '/feedback/dashboard.js'

    assert_response :ok
    assert_equal 'text/javascript', response.media_type
    assert_includes response.body, 'script[data-'
  end

  test 'dashboard title defaults to IdeasBugs' do
    authorize_admin!

    get '/feedback'

    assert_response :ok
    assert_includes response.body, 'name="csp-nonce"'
    assert_includes response.body, 'href="/feedback/dashboard.css?v='
    assert_not_includes response.body, '<style>'
    assert_includes response.body, '<h1>IdeasBugs</h1>'
    assert_includes response.body, '<title>IdeasBugs</title>'
  end

  test 'dashboard can render inside a host admin layout' do
    authorize_admin!
    Ideasbugs.config.admin_layout = 'host_admin'

    get '/feedback'

    assert_response :ok
    assert_includes response.body, 'data-host-admin-layout="ideasbugs"'
    assert_includes response.body, '<h1>IdeasBugs</h1>'
  end

  test 'serves the dashboard stylesheet as a same-origin static asset' do
    get '/feedback/dashboard.css'

    assert_response :ok
    assert_equal 'text/css', response.media_type
    assert_includes response.body, '.tabs'
    assert_includes response.body, '.ib-show { min-height: 100vh; overflow: auto; }'
  end

  test 'streams a screenshot to an admin' do
    authorize_admin!
    feedback = create_feedback_with_screenshot

    get "/feedback/feedbacks/#{feedback.id}/screenshots/#{feedback.screenshots.first.id}"

    assert_response :ok
    assert_equal 'image/png', response.media_type
    assert_includes response.headers['Content-Disposition'], 'inline'
    assert_includes response.headers['Cache-Control'], 'private'
    assert_includes response.headers['Cache-Control'], 'no-store'
    assert_equal 'nosniff', response.headers['X-Content-Type-Options']
    assert_equal feedback.screenshots.first.byte_size, response.body.bytesize
  end

  test '404s for a screenshot of another feedback' do
    authorize_admin!
    feedback = create_feedback_with_screenshot
    other = create_feedback

    get "/feedback/feedbacks/#{other.id}/screenshots/#{feedback.screenshots.first.id}"

    assert_response :not_found
  end
end
