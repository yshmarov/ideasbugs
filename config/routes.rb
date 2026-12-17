# frozen_string_literal: true

Ideasbugs::Engine.routes.draw do
  # The widget code, served same-origin (see WidgetsController for why).
  get 'widget.js', to: 'widgets#show', as: :widget
  get 'dashboard.js', to: 'widgets#dashboard', as: :dashboard_script
  get 'dashboard.css', to: 'widgets#dashboard_stylesheet', as: :dashboard_stylesheet

  # POST goes to SubmissionsController, not to this resource: the widget's write
  # endpoint is public and the rest is staff-only, and only the staff half
  # inherits config.base_controller_class. Sharing one controller would put a
  # host's admin authentication in front of someone filing a report.
  post 'feedbacks', to: 'submissions#create', as: :submissions
  resources :feedbacks, only: %i[index show] do
    # Screenshots stream through the dashboard's own gate, never via public
    # Active Storage blob URLs.
    resources :screenshots, only: :show
  end

  # The dashboard's JSON (QueueController): every read and write it makes.
  # dashboard.js draws the two pages above from it.
  scope :dashboard, as: :dashboard do
    get 'feedbacks/token', to: 'queue#token', as: :token
    resources :feedbacks, controller: 'queue', only: %i[index show update destroy] do
      member do
        post :duplicate, action: :mark_duplicate
        delete :duplicate, action: :unmark_duplicate
      end
    end
  end

  root to: 'feedbacks#index'
end
