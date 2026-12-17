# frozen_string_literal: true

require 'test_helper'

module Ideasbugs
  class DuplicatesDashboardTest < ActionDispatch::IntegrationTest
    setup do
      Ideasbugs.config.authorize_admin = ->(_request) { true }
      Ideasbugs.config.tenant = ->(request) { request.params[:tenant].presence }
    end

    def feedback!(message, **attrs)
      Feedback.create!({ kind: 'feature', message: message }.merge(attrs))
    end

    def queue
      get '/feedback/dashboard/feedbacks'
      response.parsed_body
    end

    test 'marking a duplicate takes it out of the queue and lists it on the original' do
      original = feedback!('Export to CSV')
      duplicate = feedback!('I need a CSV download', author_label: 'ada@example.com')

      post "/feedback/dashboard/feedbacks/#{duplicate.id}/duplicate", params: { original_id: "##{original.id}" }

      assert_response :ok
      assert_equal original.id, response.parsed_body.dig('original', 'id')
      assert_equal original, duplicate.reload.duplicate_of

      assert_equal([[original.id, 1]], queue['feedbacks'].map { |row| row.values_at('id', 'duplicates_count') })
      assert_equal 1, queue['counts']['open']

      get "/feedback/dashboard/feedbacks/#{original.id}"

      assert_equal [{ 'id' => duplicate.id, 'status' => 'open', 'excerpt' => 'I need a CSV download',
                      'author' => 'ada@example.com' }], response.parsed_body.dig('feedback', 'duplicates')
    end

    test 'a duplicate names its original, and can be taken back' do
      original = feedback!('Export to CSV', status: 'in_review')
      duplicate = feedback!('I need a CSV download')
      duplicate.mark_duplicate_of!(original)

      get "/feedback/dashboard/feedbacks/#{duplicate.id}"

      assert_equal original.id, response.parsed_body.dig('feedback', 'duplicate_of', 'id')
      assert_equal 'in_review', response.parsed_body.dig('feedback', 'duplicate_of', 'status')

      delete "/feedback/dashboard/feedbacks/#{duplicate.id}/duplicate"

      assert_response :ok
      assert_nil response.parsed_body.dig('feedback', 'duplicate_of')
      assert_not duplicate.reload.duplicate?
    end

    test 'an unknown or cross-tenant original is refused with a message' do
      duplicate = feedback!('Acme ask', tenant: 'acme')
      elsewhere = feedback!('Globex ask', tenant: 'globex')

      post "/feedback/dashboard/feedbacks/#{duplicate.id}/duplicate",
           params: { tenant: 'acme', original_id: elsewhere.id }

      assert_response :unprocessable_entity
      assert_equal [I18n.t('ideasbugs.dashboard.duplicate_not_found')], response.parsed_body['errors']
      assert_not duplicate.reload.duplicate?
    end

    test 'an invalid original explains why' do
      feedback = feedback!('Export to CSV')

      post "/feedback/dashboard/feedbacks/#{feedback.id}/duplicate", params: { original_id: feedback.id }

      assert_response :unprocessable_entity
      assert_match(/must be another feedback/, response.parsed_body['errors'].join)
    end
  end

  # The schema change runs outside a test transaction, and every pooled
  # connection drops its prepared statements after it: SQLite statements keep
  # the column list they were prepared with, so a later test would load rows
  # without the column.
  class DuplicatesLegacySchemaTest < ActionDispatch::IntegrationTest
    self.use_transactional_tests = false

    setup do
      Ideasbugs.config.authorize_admin = ->(_request) { true }
      @connection = Feedback.connection
      @connection.remove_index :ideasbugs_feedbacks, :duplicate_of_id
      @connection.remove_column :ideasbugs_feedbacks, :duplicate_of_id
      forget_schema
    end

    teardown do
      Feedback.delete_all
      @connection.add_reference :ideasbugs_feedbacks, :duplicate_of, index: true
      forget_schema
    end

    def forget_schema
      Feedback.connection_pool.connections.each(&:clear_cache!)
      Feedback.reset_column_information
    end

    test 'installs without the column keep a working dashboard and no duplicate controls' do
      feedback = Feedback.create!(kind: 'feature', message: 'Export to CSV')

      assert_not Feedback.tracks_duplicates?

      get '/feedback'

      assert_response :ok
      assert_equal false, JSON.parse(css_select('script[data-ideasbugs-dashboard]').first.text)['tracks_duplicates']

      get '/feedback/dashboard/feedbacks'

      assert_equal(['Export to CSV'], response.parsed_body['feedbacks'].map { |row| row['excerpt'] })

      get "/feedback/dashboard/feedbacks/#{feedback.id}"

      assert_nil response.parsed_body.dig('feedback', 'duplicate_of')
      assert_empty response.parsed_body.dig('feedback', 'duplicates')

      post "/feedback/dashboard/feedbacks/#{feedback.id}/duplicate", params: { original_id: feedback.id }

      assert_response :not_found

      delete "/feedback/dashboard/feedbacks/#{feedback.id}"

      assert_not Feedback.exists?(feedback.id)
    end
  end
end
