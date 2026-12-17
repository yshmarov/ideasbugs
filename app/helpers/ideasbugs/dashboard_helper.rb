# frozen_string_literal: true

module Ideasbugs
  module DashboardHelper
    # The labels dashboard.js renders with, from the engine's translations, so
    # the dashboard speaks the request's locale without a second copy of them.
    # Name in the config => translation key under `ideasbugs`, and its default.
    STRINGS = {
      list: ['dashboard.feedback', 'Feedback'],
      current: ['dashboard.current_feedback', 'Current feedback'],
      kind: %w[kind Type],
      all_kinds: ['dashboard.all_kinds', 'All types'],
      search: ['dashboard.search', 'Search'],
      search_placeholder: ['dashboard.search_placeholder', 'Search message, author, section…'],
      empty: ['dashboard.empty', 'Nothing here yet.'],
      newer: ['dashboard.newer', '← Newer'],
      older: ['dashboard.older', 'Older →'],
      back: ['dashboard.back', '← All feedback'],
      select: ['dashboard.select_feedback', 'Select feedback'],
      select_hint: ['dashboard.select_feedback_hint',
                    'Open an item from the list to triage it without leaving the queue.'],
      section: %w[section Section],
      from: ['dashboard.from', 'From'],
      page: ['dashboard.page', 'Page'],
      browser: ['dashboard.browser', 'Browser'],
      filed: ['dashboard.filed', 'Filed'],
      duplicate_of: ['dashboard.duplicate_of', 'Duplicate of'],
      duplicates: ['dashboard.duplicates', 'Duplicates'],
      duplicates_count: ['dashboard.duplicates_count', 'Duplicates: %{count}'],
      mark_duplicate: ['dashboard.mark_duplicate', 'Mark as duplicate of #'],
      mark_duplicate_submit: ['dashboard.mark_duplicate_submit', 'Mark duplicate'],
      not_duplicate: ['dashboard.not_duplicate', 'Not a duplicate'],
      delete: ['dashboard.delete', 'Delete'],
      delete_confirm: ['dashboard.delete_confirm', 'Delete this feedback?']
    }.each_value(&:freeze).freeze

    # Everything dashboard.js needs to render one page: which page it is, where
    # the JSON lives, the CSRF token for writes (here rather than in a meta tag,
    # which a host layout may not carry) and the labels.
    def ideasbugs_dashboard_config(mode, **extra)
      mount = root_path.chomp('/')
      strings = STRINGS.transform_values { |(key, default)| t("ideasbugs.#{key}", default: default) }
      strings[:statuses] = {}
      Ideasbugs::Feedback::STATUSES.each do |status|
        strings[:statuses][status] = t("ideasbugs.statuses.#{status}", default: status.humanize)
        strings[:"move_to_#{status}"] = t("ideasbugs.dashboard.move_to_#{status}",
                                          default: "Mark #{status.humanize.downcase}")
      end

      {
        mode: mode,
        api: "#{mount}/dashboard",
        index_path: mount.presence || '/',
        csrf_token: form_authenticity_token,
        locale: I18n.locale,
        tracks_duplicates: Ideasbugs::Feedback.tracks_duplicates?,
        strings: strings,
        **extra
      }
    end

    # The config as an inline JSON block, safe inside <script>: json_escape
    # turns <, > and & into \u escapes, so no value can close the tag early.
    def ideasbugs_dashboard_config_tag(config)
      tag.script(raw(json_escape(config.to_json)), type: 'application/json', data: { ideasbugs_dashboard: '' })
    end
  end
end
