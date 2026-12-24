# frozen_string_literal: true

# feedback_engine was renamed to ideasbugs. This gem is a thin pointer: it loads
# the new gem and aliases the constant so an existing app still boots, while
# nudging you to migrate. See https://github.com/yshmarov/ideasbugs
require "ideasbugs"

FeedbackEngine = Ideasbugs unless defined?(FeedbackEngine)

warn "[feedback_engine] This gem has been renamed to `ideasbugs`. " \
     "Update your Gemfile to `gem \"ideasbugs\"` and follow the upgrade notes " \
     "(module, initializer, `feedback_engine_tag` -> `ideasbugs_tag`, mount, and the " \
     "`feedback_engine_feedbacks` -> `ideasbugs_feedbacks` table): " \
     "https://github.com/yshmarov/ideasbugs/blob/main/CHANGELOG.md#050-2026-07-25"
