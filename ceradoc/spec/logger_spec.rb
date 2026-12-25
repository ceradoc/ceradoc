# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Logger do
  # `Warning.warn` is stubbed for the duration of each example so the
  # messages under test neither reach the real stderr nor leak between them.
  before { allow(Warning).to receive(:warn) }

  describe 'constants' do
    it 'defines BADGE' do
      expect(described_class::BADGE).to eq('Ceradoc')
    end

    it 'defines COLORS hash' do
      expect(described_class::COLORS).to be_a(Hash)
      expect(described_class::COLORS).to include(:error, :info, :warn, :success)
    end
  end

  describe '.error' do
    it 'logs an error message' do
      described_class.error('Test error')
      expect(Warning).to have_received(:warn).with(a_string_including('ERROR').and(include('Test error')))
    end
  end

  describe '.info' do
    it 'logs an info message' do
      described_class.info('Test info')
      expect(Warning).to have_received(:warn).with(a_string_including('INFO').and(include('Test info')))
    end
  end

  describe '.warn' do
    it 'logs a warning message' do
      described_class.warn('Test warning')
      expect(Warning).to have_received(:warn).with(a_string_including('WARN').and(include('Test warning')))
    end
  end

  describe '.success' do
    it 'logs a success message' do
      described_class.success('Test success')
      expect(Warning).to have_received(:warn).with(a_string_including('SUCCESS').and(include('Test success')))
    end
  end

  describe '.log' do
    it 'formats and outputs the message' do
      described_class.send(:log, 'Test message', :info)
      expect(Warning).to have_received(:warn).with(a_string_including('[Ceradoc]'))
    end
  end

  describe 'message formatting' do
    it 'includes the badge' do
      described_class.info('Test')
      expect(Warning).to have_received(:warn).with(a_string_including('[Ceradoc]'))
    end

    it 'includes the message type in uppercase' do
      described_class.info('Test')
      expect(Warning).to have_received(:warn).with(a_string_including('INFO'))
    end

    it 'includes the message content' do
      described_class.info('My custom message')
      expect(Warning).to have_received(:warn).with(a_string_including('My custom message'))
    end
  end
end
