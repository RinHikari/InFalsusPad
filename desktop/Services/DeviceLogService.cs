using System;
using System.Collections.Generic;
using System.Text;

namespace InFalsusPad.Services
{
    public sealed class DeviceLogService
    {
        private const int MaxEntries = 300;
        private readonly object _lock = new object();
        private readonly LinkedList<string> _entries = new LinkedList<string>();
        private long _version;

        public long Version
        {
            get
            {
                lock (_lock) return _version;
            }
        }

        public void Info(string message) => Append("INFO", message);
        public void Success(string message) => Append("OK  ", message);
        public void Warn(string message) => Append("WARN", message);
        public void Error(string message) => Append("ERR ", message);

        private void Append(string level, string message)
        {
            string line = $"[{DateTime.Now:HH:mm:ss.fff}] [{level}] {message}";
            lock (_lock)
            {
                _entries.AddLast(line);
                while (_entries.Count > MaxEntries)
                {
                    _entries.RemoveFirst();
                }
                _version++;
            }
        }

        public void Clear()
        {
            lock (_lock)
            {
                _entries.Clear();
                _version++;
            }
        }

        public string GetSnapshotText()
        {
            lock (_lock)
            {
                if (_entries.Count == 0) return "暂无设备日志。";
                var sb = new StringBuilder(_entries.Count * 64);
                foreach (string entry in _entries)
                {
                    sb.AppendLine(entry);
                }
                return sb.ToString();
            }
        }
    }
}
