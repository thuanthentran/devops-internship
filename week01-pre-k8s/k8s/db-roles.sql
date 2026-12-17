\getenv api_pw API_DB_PASSWORD
\getenv java_pw JAVA_DB_PASSWORD
\getenv rust_pw RUST_DB_PASSWORD
\getenv python_pw PYTHON_DB_PASSWORD
\getenv exporter_pw EXPORTER_DB_PASSWORD

-- Tạo role nếu chưa có
SELECT format('CREATE ROLE %I LOGIN', r)
FROM unnest(ARRAY['music_api','music_java','music_rust','music_python','music_exporter']) AS r
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = r) \gexec

-- Đặt (hoặc đổi) mật khẩu
ALTER ROLE music_api PASSWORD :'api_pw';
ALTER ROLE music_java PASSWORD :'java_pw';
ALTER ROLE music_rust PASSWORD :'rust_pw';
ALTER ROLE music_python PASSWORD :'python_pw';
ALTER ROLE music_exporter PASSWORD :'exporter_pw';

GRANT SELECT ON artists, genres TO music_api;
GRANT SELECT ON playlists, playlist_songs, songs, artists, genres TO music_java;
GRANT SELECT ON songs, artists, genres TO music_rust;
GRANT SELECT ON songs, artists, genres, playlists, playlist_songs TO music_python;
GRANT SELECT, INSERT ON users TO music_api;
GRANT USAGE ON SEQUENCE users_id_seq TO music_api;
-- music_exporter chỉ đếm dòng (COUNT(*)), không đọc nội dung: users chỉ cấp cột id (không chạm email/hash).
GRANT SELECT ON artists, genres, songs, playlists, playlist_songs TO music_exporter;
GRANT SELECT (id) ON users TO music_exporter;
