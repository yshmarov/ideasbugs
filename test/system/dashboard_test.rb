# frozen_string_literal: true

require 'test_helper'

class DashboardSystemTest < ApplicationSystemTestCase
  setup do
    Ideasbugs.config.authorize_admin = ->(_request) { true }
    ActionController::Base.allow_forgery_protection = true
    @feedback = create_feedback(message: 'Export is broken')
  end

  teardown { ActionController::Base.allow_forgery_protection = false }

  def create_feedback(**attrs)
    Ideasbugs::Feedback.create!({ kind: 'bug', message: 'It broke' }.merge(attrs))
  end

  test 'opening, filtering and searching happen in place, and Back walks through them' do
    create_feedback(message: 'Dark mode', kind: 'feature')
    visit '/feedback'
    page.execute_script('window.samePage = true')

    click_link 'Export is broken'
    assert_selector '.detail-panel .message', text: 'Export is broken'
    assert_selector '.record-row.active[aria-current]', text: 'Export is broken'
    assert_current_path "/feedback?feedback_id=#{@feedback.id}"

    select 'Feature request', from: 'kind'
    assert_no_selector '.record-row', text: 'Export is broken'
    assert_selector '.empty-state'

    fill_in 'q', with: 'nothing like it'
    click_button 'Search'
    assert_selector '.record-list .empty'

    page.go_back
    assert_selector '.record-row', text: 'Dark mode'
    page.go_back
    assert_selector '.detail-panel .message', text: 'Export is broken'
    assert page.evaluate_script('window.samePage'), 'the page was reloaded'
  end

  test 'a status change moves the feedback to its tab and keeps it open, on both pages' do
    ["/feedback?feedback_id=#{@feedback.id}", "/feedback/feedbacks/#{@feedback.id}"].each do |path|
      @feedback.update!(status: 'open')
      visit path
      within('.status-switch') { click_button 'Resolved' }

      assert_selector '.status-switch .status-resolved.current'
      assert_equal 'Resolved', page.evaluate_script('document.activeElement.textContent')
      assert_predicate @feedback.reload, :resolved?
    end

    visit "/feedback?feedback_id=#{@feedback.id}"
    within('.status-switch') { click_button 'In review' }
    assert_selector '.tabs a', text: /In review\s+1/
    assert_no_selector '.record-list .record-row'
    assert_selector '.detail-panel .message', text: 'Export is broken'
  end

  test 'marking a duplicate opens the original, and it can be taken back' do
    duplicate = create_feedback(message: 'CSV export fails')
    visit "/feedback?feedback_id=#{duplicate.id}"

    fill_in 'original_id', with: '0'
    click_button 'Mark duplicate'
    assert_selector '.flash.alert', text: 'No feedback with that number.'
    assert_field 'original_id', with: '0'

    fill_in 'original_id', with: "##{@feedback.id}"
    click_button 'Mark duplicate'
    assert_selector '.duplicates .record-row', text: 'CSV export fails'
    assert_selector '.record-list .record-row', count: 1, text: 'Duplicates: 1'

    find('.duplicates .record-row').click
    assert_selector '.duplicate-of', text: "Duplicate of ##{@feedback.id}"
    assert_no_selector '.status-switch'
    click_button 'Not a duplicate'
    assert_selector '.record-list .record-row', count: 2
    assert_selector '.status-switch'
  end

  test 'deleting asks first' do
    visit "/feedback?feedback_id=#{@feedback.id}"

    dismiss_confirm('Delete this feedback?') { click_button 'Delete' }
    assert Ideasbugs::Feedback.exists?(@feedback.id)

    accept_confirm('Delete this feedback?') { click_button 'Delete' }
    assert_selector '.record-list .empty'
    assert_selector '.empty-state'
    assert_not Ideasbugs::Feedback.exists?(@feedback.id)
    assert_current_path '/feedback'
  end

  test 'the list picks up new feedback without losing focus or the open one' do
    visit "/feedback?feedback_id=#{@feedback.id}"
    assert_selector '.detail-panel'
    assert_selector '.record-row'
    page.execute_script("document.querySelector('.record-row').focus()")

    create_feedback(message: 'Just arrived')
    page.execute_script("document.dispatchEvent(new Event('visibilitychange'))")

    assert_selector '.record-row', text: 'Just arrived'
    assert_selector '.detail-panel .message', text: 'Export is broken'
    assert_equal @feedback.id.to_s,
                 page.evaluate_script("document.activeElement.getAttribute('data-record-id')")
  end

  test 'what people submit is text, and only web addresses in it are links' do
    hostile = create_feedback(
      message: "<img src=x onerror=\"document.title='owned'\"> see https://example.com/a, javascript:alert(1)",
      author_label: '<b>Ada</b>', section: '<script>1</script>', page_url: 'javascript:alert(1)'
    )
    visit "/feedback?feedback_id=#{hostile.id}"

    assert_selector '.detail-panel .message', text: '<img src=x'
    assert_no_selector '.detail-panel img'
    assert_selector '.record-meta', text: '<b>Ada</b>'
    assert_equal(['https://example.com/a'], all('.detail-panel .message a').map { |link| link['href'] })
    assert_no_selector 'a[href^="javascript"]'
    assert_equal 'IdeasBugs', page.title
  end

  test 'a link to feedback that is gone shows the list' do
    visit '/feedback?feedback_id=0'

    assert_selector '.empty-state'
    assert_selector '.record-row', text: 'Export is broken'
    assert_current_path '/feedback'
  end

  # Turbo Drive restores a page from its cache already drawn, then runs the
  # body's scripts again.
  test 'running again on a page that is already drawn does not double it' do
    visit '/feedback'
    assert_selector '.record-row', count: 1

    page.execute_script(<<~JS)
      var script = document.createElement('script');
      script.src = document.querySelector('script[src*="dashboard.js"]').src;
      document.body.appendChild(script);
      script.onload = function () { window.ranAgain = true; };
    JS
    assert page.evaluate_async_script(<<~JS)
      var done = arguments[0];
      setInterval(function () { if (window.ranAgain) done(true); }, 20);
    JS

    assert_selector '.dashboard-shell', count: 1
    assert_selector '.record-row', count: 1
  end

  test 'an expired CSRF token reloads the page once' do
    visit "/feedback?feedback_id=#{@feedback.id}"
    assert_selector '.status-switch'
    page.execute_script("document.body.setAttribute('data-stale', '')")
    page.driver.browser.manage.delete_all_cookies

    within('.status-switch') { click_button 'Resolved' }
    assert_no_selector 'body[data-stale]'
    assert_selector '.status-switch .status-open.current'

    within('.status-switch') { click_button 'Resolved' }
    assert_selector '.status-switch .status-resolved.current'
  end
end
