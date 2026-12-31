require "tmpdir"

module CommandLog
  def record_calls(name)
    path = ENV.fetch("PATH")
    Dir.mktmpdir do |directory|
      executable = "#{directory}/#{name}"
      File.symlink("#{__dir__}/record-#{name}", executable)
      ENV["PATH"] = "#{directory}:#{path}"
      yield
      File.readlines("#{executable}.log", chomp: true)
    ensure
      ENV["PATH"] = path
    end
  end
end
