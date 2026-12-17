# frozen_string_literal: true

require 'test_helper'

# The dashboard's JSON: what dashboard.js reads and writes.
class QueueTest < ActionDispatch::IntegrationTest
  setup { Ideasbugs.config.authorize_admin = ->(_request) { true } }

  def create_feedback(**attrs)
    Ideasbugs::Feedback.create!({ kind: 'bug', message: 'It broke' }.merge(attrs))
  end

  def queue(**params)
    get '/feedback/dashboard/feedbacks', params: params
    assert_response :ok
    response.parsed_body
  end

  def excerpts(**) = queue(**)['feedbacks'].map { |row| row['excerpt'] }

  def token
    get '/feedback/dashboard/feedbacks/token'
    response.parsed_body['token']
  end

  test 'the queue loads its screenshots once, however many rows it has' do
    queries = lambda do
      seen = []
      count = ->(*, payload) { seen << payload[:sql] if payload[:sql].include?('active_storage_attachments') }
      ActiveSupport::Notifications.subscribed(count, 'sql.active_record') { queue }
      seen.size
    end
    create_feedback
    queue
    before = queries.call
    3.times { create_feedback }

    assert_equal before, queries.call
  end

  # A host's uuid keys carry no order, so the list may not lean on ids.
  test 'the list is newest first by time, whatever the ids say' do
    create_feedback(message: 'newest')
    create_feedback(message: 'older', created_at: 1.day.ago)

    assert_equal %w[newest older], excerpts
  end

  test 'every endpoint is behind authorize_admin' do
    feedback = create_feedback
    Ideasbugs.config.authorize_admin = ->(_request) { false }
    path = "/feedback/dashboard/feedbacks/#{feedback.id}"

    [[:get, '/feedback/dashboard/feedbacks'], [:get, '/feedback/dashboard/feedbacks/token'], [:get, path],
     [:patch, path], [:delete, path], [:post, "#{path}/duplicate"], [:delete, "#{path}/duplicate"]].each do |verb, url|
      public_send(verb, url)
      assert_response :forbidden, "#{verb} #{url}"
    end
    assert Ideasbugs::Feedback.exists?(feedback.id)
  end

  test 'lists open feedback with a count for every status' do
    create_feedback(message: 'Open bug', section: 'Billing', author_label: 'ada@example.com')
    create_feedback(message: 'Solved one', status: 'resolved')

    data = queue

    assert_equal 'open', data['status']
    assert_equal({ 'open' => 1, 'in_review' => 0, 'resolved' => 1 }, data['counts'])
    assert_equal(%w[bug feature other], data['kinds'].map { |kind| kind['value'] })
    row = data['feedbacks'].sole
    assert_equal ['Open bug', 'Billing', 'ada@example.com', 0, 0],
                 row.values_at('excerpt', 'section', 'author', 'duplicates_count', 'screenshots_count')
  end

  test 'searches message, author, and section, case-insensitively' do
    create_feedback(message: 'Dark mode please')
    create_feedback(message: 'Broken button', author_label: 'darko@example.com')
    create_feedback(message: 'Slow page', section: 'Darkroom')
    create_feedback(message: 'Something different')

    assert_equal ['Slow page', 'Broken button', 'Dark mode please'], excerpts(q: 'DARK')
  end

  test 'treats LIKE wildcards in the query literally' do
    create_feedback(message: 'Discount is 100% off')
    create_feedback(message: 'Plain message')

    assert_equal ['Discount is 100% off'], excerpts(q: '100%')
  end

  test 'filters by status and kind' do
    create_feedback(message: 'A bug in review', status: 'in_review')
    create_feedback(message: 'A feature idea', kind: 'feature', status: 'in_review')

    assert_equal ['A feature idea'], excerpts(status: 'in_review', kind: 'feature')
  end

  test 'an unknown status, kind or page falls back instead of failing' do
    create_feedback

    assert_equal ['It broke'], excerpts(status: 'nope', kind: 'nope', page: '-3')
  end

  test 'pages through the queue' do
    51.times { |n| create_feedback(message: "Report #{n}") }

    assert_equal [50, true], [queue['feedbacks'].size, queue['more']]
    assert_equal [['Report 0'], false], [excerpts(page: 2), queue(page: 2)['more']]
  end

  test 'one feedback comes with everything its panel shows' do
    feedback = create_feedback(section: 'Billing', page_url: 'http://example.com/x', author_label: 'ada@example.com',
                               user_agent: 'Firefox')
    feedback.screenshots.attach(io: File.open(file_fixture('tiny.png')), filename: 'tiny.png',
                                content_type: 'image/png')

    get "/feedback/dashboard/feedbacks/#{feedback.id}"

    data = response.parsed_body['feedback']
    assert_equal ['It broke', 'Billing', 'http://example.com/x', 'ada@example.com', 'Firefox'],
                 data.values_at('message', 'section', 'page_url', 'author_reference', 'user_agent')
    # The gated engine route, never a blob URL.
    assert_equal [{ 'url' => "/feedback/feedbacks/#{feedback.id}/screenshots/#{feedback.screenshots.first.id}",
                    'filename' => 'tiny.png' }], data['screenshots']
  end

  test 'an unknown id is a JSON 404' do
    get '/feedback/dashboard/feedbacks/0'

    assert_response :not_found
    assert_equal ['Not found'], response.parsed_body['errors']
  end

  test 'updates the status, and refuses one that does not exist' do
    feedback = create_feedback

    patch "/feedback/dashboard/feedbacks/#{feedback.id}", params: { feedback: { status: 'resolved' } }

    assert_response :ok
    assert_equal 'resolved', response.parsed_body.dig('feedback', 'status')
    assert_equal 'resolved', feedback.reload.status

    patch "/feedback/dashboard/feedbacks/#{feedback.id}", params: { feedback: { status: 'nope' } }

    assert_response :unprocessable_entity
    assert_predicate response.parsed_body['errors'], :any?
    assert_equal 'resolved', feedback.reload.status
  end

  test 'deletes feedback' do
    feedback = create_feedback

    delete "/feedback/dashboard/feedbacks/#{feedback.id}"

    assert_response :no_content
    assert_not Ideasbugs::Feedback.exists?(feedback.id)
  end

  test 'the token moves with anything the list shows' do
    feedback = create_feedback
    tokens = [token]
    create_feedback
    tokens << token
    feedback.update!(status: 'resolved', updated_at: 1.minute.from_now)
    tokens << token
    feedback.destroy!
    tokens << token

    assert_equal tokens.uniq, tokens
    assert_equal token, queue['token']
  end

  test 'writes need the CSRF token' do
    feedback = create_feedback
    ActionController::Base.allow_forgery_protection = true

    delete "/feedback/dashboard/feedbacks/#{feedback.id}"

    assert_response :unprocessable_entity
    assert Ideasbugs::Feedback.exists?(feedback.id)

    get '/feedback'
    csrf = JSON.parse(css_select('script[data-ideasbugs-dashboard]').first.text)['csrf_token']
    delete "/feedback/dashboard/feedbacks/#{feedback.id}", headers: { 'X-CSRF-Token' => csrf }

    assert_response :no_content
  ensure
    ActionController::Base.allow_forgery_protection = false
  end
end
