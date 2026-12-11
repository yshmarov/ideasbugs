# frozen_string_literal: true

require 'rails'
require 'ideasbugs'
require 'active_support/test_case'
require 'minitest/autorun'

class RactorSupportTest < ActiveSupport::TestCase
  setup do
    skip 'Ractor callback isolation requires Ruby 4.0+' unless defined?(Ractor.shareable_lambda)
  end

  test 'default callbacks and configuration work inside a non-main Ractor' do
    original = Ideasbugs::Configuration.new
    shared = Ideasbugs::RactorSupport.configuration(original)
    assert Ractor.shareable?(shared)
    assert_predicate shared, :frozen?
    refute_predicate original, :frozen?
    assert Ractor.new(shared) { |config| config.enabled.call(nil) }.value
    assert_nil Ractor.new(shared) { |config| config.current_user.call(nil) }.value if shared.respond_to?(:current_user)
  end

  test 'request callbacks keep lambda arity and run separately for each request' do
    original = Ideasbugs::Configuration.new
    callback = ->(request) { request.fetch(:allowed) }
    original.enabled = callback
    shared = Ideasbugs::RactorSupport.configuration(original)
    assert_predicate shared.enabled, :lambda?
    assert_equal 1, shared.enabled.arity
    assert_equal [true, false], Ractor.new(shared) { |config|
      [config.enabled.call(allowed: true), config.enabled.call(allowed: false)]
    }.value
    assert_same callback, original.enabled
    refute_predicate original.enabled, :frozen?
  end

  test 'unsafe callback captures fail with the setting name without mutating the original' do
    state = []
    original = Ideasbugs::Configuration.new
    original.enabled = ->(_request) { state << true }
    error = assert_raises(ArgumentError) { Ideasbugs::RactorSupport.configuration(original) }
    assert_includes error.message, 'Ideasbugs.config.enabled'
    assert_empty state
    refute_predicate original, :frozen?
    original.enabled.call(nil)
    assert_equal [true], state
  end

  test 'isolated callbacks preserve explicit shareable receivers' do
    original = Ideasbugs::Configuration.new
    original.enabled = Ractor.shareable_lambda(self: Ideasbugs) { |_request| self == Ideasbugs }
    shared = Ideasbugs::RactorSupport.configuration(original)
    assert Ractor.new(shared) { |config| config.enabled.call(nil) }.value
    assert_same original.enabled, shared.enabled
  end

  test 'ordinary procs retain their lenient arity' do
    original = Ideasbugs::Configuration.new
    original.enabled = proc { |request| request }
    shared = Ideasbugs::RactorSupport.configuration(original)
    refute_predicate shared.enabled, :lambda?
    assert Ractor.new(shared) { |config| config.enabled.call(true, :ignored) }.value
  end

  test 'freezing a snapshot leaves host values mutable and detached' do
    original = Ideasbugs::Configuration.new
    original.mount_path = +'/custom'
    shared = Ideasbugs::RactorSupport.configuration(original)
    original.mount_path << '/changed'
    assert_equal '/custom', shared.mount_path
    assert_equal '/custom/changed', original.mount_path
    assert_predicate shared.mount_path, :frozen?
  end

  test 'rate limit callbacks keep lambda arity and reject mutable captures' do
    original = Ideasbugs::Configuration.new
    original.rate_limit = { to: 2, within: 60, by: -> { :bucket }, with: proc { :limited } }
    shared = Ideasbugs::RactorSupport.configuration(original)
    assert Ractor.shareable?(shared)
    callback = shared.rate_limit.fetch(:by)
    assert_predicate callback, :lambda?
    assert_equal 0, callback.arity
    # Ractor requires an isolated Ruby block; Symbol#to_proc is not isolated.
    # rubocop:disable Style/SymbolProc
    assert_equal :bucket, Ractor.new(callback) { |handler| handler.call }.value
    # rubocop:enable Style/SymbolProc
    refute_predicate shared.rate_limit.fetch(:with), :lambda?

    state = []
    original.rate_limit = { by: -> { state << true } }
    error = assert_raises(ArgumentError) { Ideasbugs::RactorSupport.configuration(original) }
    assert_includes error.message, 'Ideasbugs.config.rate_limit'
    refute_predicate state, :frozen?
  end

  test 'ordinary configuration remains mutable without ractorize' do
    Ideasbugs.config.enabled = ->(_request) { false }
    refute Ideasbugs.config.enabled.call(nil)
    refute_predicate Ideasbugs.config, :frozen?
  end

  test 'attribute decorators are bridged inside a wrapper around them' do
    wrapper = Struct.new(:decorator) do
      def call(name, type) = decorator.call(name, type)
    end
    pending = Struct.new(:names, :decorator)
    validate = true
    decorator = ->(name, type) { [name, type, validate] }
    validate = {}
    assert_raises(Ractor::IsolationError) { Ractor.make_shareable(wrapper.new(decorator)) }

    modification = pending.new(['status'], wrapper.new(decorator))
    Ideasbugs::RactorSupport.bridge_decorator(modification)

    assert_instance_of Ideasbugs::RactorSupport::Decorator, modification.decorator.decorator
    assert Ractor.shareable?(Ractor.make_shareable(modification))
    assert_equal ['status', 'string', {}], modification.decorator.call('status', 'string')
  end
end
