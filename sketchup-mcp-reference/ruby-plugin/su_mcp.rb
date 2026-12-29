# frozen_string_literal: true

require_relative 'main'

module SU_MCP
  # Entry point for SketchUp plugin loader
  def self.start_server(port = Config::DEFAULT_PORT)
    Plugin.start(port)
  end

  def self.stop_server
    Plugin.stop
  end

  def self.restart_server
    Plugin.restart
  end

  def self.server
    Plugin.server
  end

  def self.status
    Plugin.status
  end
end