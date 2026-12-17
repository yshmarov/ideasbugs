# frozen_string_literal: true

module Ideasbugs
  # The dashboard as JSON: every read and write it makes, for dashboard.js.
  # Gated by config.authorize_admin and scoped to the request's tenant, so a
  # cross-tenant or unknown id is a 404. A refused change is a 422 with
  # { errors: [...] }, never a redirect with a flash.
  #
  # Inherits DashboardController, so a host's base_controller_class and its
  # CSRF setup apply here too. Writes need the X-CSRF-Token header.
  class QueueController < DashboardController
    PER_PAGE = 50

    before_action :set_feedback, except: %i[index token]
    before_action :require_duplicates, only: %i[mark_duplicate unmark_duplicate]

    # GET dashboard/feedbacks?status=&kind=&q=&page=
    def index
      status = Feedback::STATUSES.include?(params[:status]) ? params[:status] : 'open'
      page = params[:page].to_i.clamp(1, 1_000_000)
      rows = filtered(with_screenshots(tenant_scope.originals.where(status: status)))
             .newest_first.offset((page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
      feedbacks = rows.first(PER_PAGE)
      counts = tenant_scope.originals.group(:status).count
      duplicates = duplicate_counts(feedbacks)

      render json: {
        status: status,
        counts: Feedback::STATUSES.index_with { |name| counts.fetch(name, 0) },
        kinds: Ideasbugs.config.kinds.map { |kind| { value: kind.to_s, label: kind_label(kind.to_s) } },
        page: page,
        more: rows.size > PER_PAGE,
        token: queue_token,
        feedbacks: feedbacks.map { |feedback| row_json(feedback, duplicates.fetch(feedback.id, 0)) }
      }
    end

    # GET dashboard/feedbacks/token — cheap: changes whenever the list would.
    def token
      render json: { token: queue_token }
    end

    # GET dashboard/feedbacks/:id
    def show
      render_feedback
    end

    # PATCH dashboard/feedbacks/:id — feedback[status].
    def update
      @feedback.update!(params.require(:feedback).permit(:status))
      render_feedback
    rescue ActiveRecord::RecordInvalid => e
      refuse(e.record.errors.full_messages)
    end

    # DELETE dashboard/feedbacks/:id
    def destroy
      @feedback.destroy!
      head :no_content
    end

    # POST dashboard/feedbacks/:id/duplicate — original_id, "7" or "#7". Files
    # it under another one asking for the same thing. Both ends resolve through
    # the tenant scope, so a duplicate can never point across boards.
    def mark_duplicate
      original = tenant_scope.find_by(id: params[:original_id].to_s.delete_prefix('#').strip)
      unless original
        return refuse([t('ideasbugs.dashboard.duplicate_not_found', default: 'No feedback with that number.')])
      end

      @feedback.mark_duplicate_of!(original)
      render json: { original: link_json(@feedback.duplicate_of) }
    rescue ActiveRecord::RecordInvalid => e
      refuse(e.record.errors.full_messages)
    end

    # DELETE dashboard/feedbacks/:id/duplicate
    def unmark_duplicate
      @feedback.unmark_duplicate!
      render_feedback
    end

    private

    def set_feedback
      @feedback = tenant_scope.find_by(id: params[:id])
      render json: { errors: ['Not found'] }, status: :not_found unless @feedback
    end

    def require_duplicates
      render json: { errors: ['Not found'] }, status: :not_found unless Feedback.tracks_duplicates?
    end

    def refuse(messages)
      render json: { errors: messages }, status: :unprocessable_entity
    end

    def render_feedback
      render json: { feedback: feedback_json(@feedback) }
    end

    def filtered(scope)
      scope = scope.where(kind: params[:kind]) if Ideasbugs.config.kinds.map(&:to_s).include?(params[:kind])
      query = params[:q].to_s.strip
      query.empty? ? scope : search(scope, query)
    end

    # Case-insensitive match on the free-text columns. LOWER() keeps it
    # portable across SQLite/PostgreSQL/MySQL, and the explicit ESCAPE makes
    # the sanitized backslash escapes work on SQLite, which has no default
    # LIKE escape character.
    def search(scope, query)
      scope.where(
        "LOWER(message) LIKE :q ESCAPE '\\' OR LOWER(COALESCE(author_label, '')) LIKE :q ESCAPE '\\' " \
        "OR LOWER(COALESCE(section, '')) LIKE :q ESCAPE '\\'",
        q: "%#{Feedback.sanitize_sql_like(query.downcase)}%"
      )
    end

    # One grouped query for the whole page rather than a count per row.
    def duplicate_counts(feedbacks)
      return {} unless Feedback.tracks_duplicates?

      tenant_scope.where(duplicate_of_id: feedbacks.map(&:id)).group(:duplicate_of_id).count
    end

    # Changes with every new, edited or deleted feedback in the tenant.
    def queue_token
      [tenant_scope.count, tenant_scope.maximum(:updated_at)&.to_f].join('-')
    end

    def kind_label(kind)
      t("ideasbugs.kinds.#{kind}", default: kind.humanize)
    end

    # One row of the list.
    def row_json(feedback, duplicates_count)
      link_json(feedback).merge(
        kind: feedback.kind,
        kind_label: kind_label(feedback.kind),
        section: feedback.section.presence,
        created_at: feedback.created_at.iso8601,
        duplicates_count: duplicates_count,
        screenshots_count: feedback.screenshots? ? feedback.screenshots.size : 0
      )
    end

    # A feedback as another one refers to it.
    def link_json(feedback)
      { id: feedback.id, status: feedback.status, excerpt: feedback.message.truncate(120),
        author: feedback.author_label.presence }
    end

    def feedback_json(feedback)
      duplicates = Feedback.tracks_duplicates? ? feedback.duplicates.newest_first.to_a : []

      {
        id: feedback.id,
        status: feedback.status,
        kind: feedback.kind,
        kind_label: kind_label(feedback.kind),
        section: feedback.section.presence,
        message: feedback.message,
        author_reference: feedback.author_reference,
        page_url: feedback.page_url.presence,
        user_agent: feedback.user_agent.presence,
        created_at: feedback.created_at.iso8601,
        screenshots: screenshots_json(feedback),
        duplicate_of: (link_json(feedback.duplicate_of) if feedback.duplicate?),
        duplicates: duplicates.map { |duplicate| link_json(duplicate) }
      }
    end

    # At the engine's gated route, never a public blob URL.
    # Loaded with the rows: each says how many screenshots it has.
    def with_screenshots(scope)
      Feedback.method_defined?(:screenshots) ? scope.preload(:screenshots_attachments) : scope
    end

    def screenshots_json(feedback)
      return [] unless feedback.screenshots?

      feedback.screenshots.map do |screenshot|
        { url: feedback_screenshot_path(feedback, screenshot.id), filename: screenshot.filename.to_s }
      end
    end
  end
end
