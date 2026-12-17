# frozen_string_literal: true

module Ideasbugs
  # The dashboard's pages. Each renders a shell — the host or gem layout, the
  # dashboard's assets and a config block — that dashboard.js fills from
  # QueueController, which does every read and write.
  class FeedbacksController < DashboardController
    # ?feedback_id= selects one beside the list.
    def index; end

    # 404s here, before any JavaScript runs, for an id outside the tenant.
    def show
      @feedback = tenant_scope.find(params[:id])
    end
  end
end
