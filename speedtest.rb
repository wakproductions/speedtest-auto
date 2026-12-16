#!/usr/bin/env ruby

require 'net/http'
require 'json'
require 'time'
require 'open3'

CURRENT_DIR = File.dirname(File.expand_path(__FILE__))
OUTPUT_FILE = File.join(CURRENT_DIR, 'data', 'speedtest-output.csv')
SERVER_LIST_FILE = File.join(CURRENT_DIR, 'data', 'server-list.txt')
SPEEDTEST_BIN = ENV.fetch('SPEEDTEST_BIN', 'speedtest')

def speedtest_installed?
  ENV['PATH'].to_s.split(File::PATH_SEPARATOR).any? do |dir|
    path = File.join(dir, SPEEDTEST_BIN)
    File.file?(path) && File.executable?(path)
  end || (File.file?(SPEEDTEST_BIN) && File.executable?(SPEEDTEST_BIN))
end

def create_output_file
  return if File.exist?(OUTPUT_FILE)

  headers = "Time\tServer\tPing\tDownload\tUpload\tMy IP Address\n"
  File.write(OUTPUT_FILE, headers)
end

def get_ip_address
  Net::HTTP.get(URI('https://api.ipify.org')).strip
rescue StandardError => e
  warn "Could not determine public IP address: #{e.message}"
  ''
end

def run_speedtest(server, ip_address: '')
  puts "Running Speedtest - #{server}"
  # --accept-license/--accept-gdpr are required for non-interactive (cron) runs
  stdout, stderr, status = Open3.capture3(
    SPEEDTEST_BIN, '-s', server, '-f', 'json', '--accept-license', '--accept-gdpr'
  )
  unless status.success?
    warn "Speedtest failed for server #{server}: #{stderr.strip}"
    return
  end

  result = JSON.parse(stdout)

  # Time,Server,Ping,Download,Upload,IP Address
  values = [
    Time.now.utc.iso8601,
    "#{result.dig('server', 'location')} (#{result.dig('server', 'name')})",
    result.dig('ping', 'latency'),
    (result.dig('download', 'bandwidth').to_f * 8 / 1_000_000).round(2),
    (result.dig('upload', 'bandwidth').to_f * 8 / 1_000_000).round(2),
    ip_address
  ]
  line = "#{values.join("\t")}\n"
  puts "Result: #{line}"

  File.open(OUTPUT_FILE, 'a') { |f| f.write(line) }
rescue JSON::ParserError => e
  warn "Could not parse speedtest output for server #{server}: #{e.message}"
end

unless speedtest_installed?
  abort "Error: '#{SPEEDTEST_BIN}' command not found. Install the Ookla Speedtest CLI: " \
        'https://www.speedtest.net/apps/cli'
end

create_output_file

servers = File.readlines(SERVER_LIST_FILE, chomp: true)
              .map(&:strip)
              .reject { |line| line.empty? || line.start_with?('#') }

ip_address = get_ip_address
servers.each { |server| run_speedtest(server, ip_address:) }
