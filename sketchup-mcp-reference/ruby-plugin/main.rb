# frozen_string_literal: true
# SketchUp MCP Server - Modular Architecture
# Entry point for the SketchUp Ruby plugin

require 'sketchup'
require 'json'
require 'socket'
require 'fileutils'
require 'set'

# Load core modules
require_relative 'config'
require_relative 'utils/logger'
require_relative 'utils/entity_finder'
require_relative 'utils/validation'
require_relative 'utils/cad_unit_detector'
require_relative 'utils/edge_refiner'

# Load tools
require_relative 'tools/base_tool'
require_relative 'tools/geometry_tools'
require_relative 'tools/material_tools'
require_relative 'tools/boolean_tools'
require_relative 'tools/edge_tools'
require_relative 'tools/joinery_tools'
require_relative 'tools/management_tools'
require_relative 'tools/camera_tools'
require_relative 'tools/eval_tool'
require_relative 'tools/cad_importer_tool'
require_relative 'tools/pdf_import_tool'
require_relative 'tools/screenshot_tool'
require_relative 'tools/beginner_tools'

# Load server components
require_relative 'server/connection'
require_relative 'server/router'
require_relative 'server/protocol'
require_relative 'server/server'

module SU_MCP
  # Main entry point
  class Plugin
    def self.start(port = Config::DEFAULT_PORT)
      @server = Server::Server.new(port)
      @server.start
    end

    def self.stop
      @server&.stop
    end

    def self.server
      @server
    end

    def self.restart(port = Config::DEFAULT_PORT)
      stop
      start(port)
    end

    def self.status
      if @server&.running
        { running: true, port: @server.port, clients: @server.client_count }
      else
        { running: false }
      end
    end
  end
end

# SketchUp Plugin Menu Registration
unless file_loaded?(__FILE__)
  menu = UI.menu("Plugins").add_submenu("MCP Server v2.0")
  menu.add_item("Start Server") { SU_MCP::Plugin.start }
  menu.add_item("Stop Server") { SU_MCP::Plugin.stop }
  menu.add_item("Restart Server") { SU_MCP::Plugin.restart }
  menu.add_separator
  menu.add_item("Show Status") {
    status = SU_MCP::Plugin.status
    if status[:running]
      UI.messagebox("MCP Server: Running on port #{status[:port]}\nConnected clients: #{status[:clients]}")
    else
      UI.messagebox("MCP Server: Stopped")
    end
  }
  menu.add_item("Show Clients") {
    server = SU_MCP::Plugin.server
    if server&.running
      info = server.client_info
      msg = "Connected Clients (#{info.size}):\n"
      info.each_with_index do |client, i|
        msg += "#{i+1}. #{client[:peer]} - #{client[:state]} - #{client[:idle_time]}s idle\n"
      end
      UI.messagebox(msg)
    else
      UI.messagebox("Server not running")
    end
  }

  file_loaded(__FILE__)
end