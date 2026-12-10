// db.js — auto-select MariaDB or SQLite based on env
import sqlite3 from 'sqlite3';
import { open } from 'sqlite';
import { fileURLToPath } from 'url';
import { dirname, join } from 'path';

const __dirname = dirname(fileURLToPath(import.meta.url));

// If DB_NAME is a .db file, use SQLite. Otherwise use MariaDB.
const dbPath = process.env.DB_PATH || './data/app.db';

let db;

if (process.env.DB_NAME && !process.env.DB_NAME.endsWith('.db')) {
  // Use MariaDB
  const mysql = await import('mysql2/promise');
  db = mysql.createPool({
    host:     process.env.DB_HOST     || 'localhost',
    port:     parseInt(process.env.DB_PORT || '3306'),
    user:     process.env.DB_USER,
    password: process.env.DB_PASSWORD,
    database: process.env.DB_NAME,
    waitForConnections: true,
    connectionLimit: 10,
    queueLimit: 0,
    timezone: '+00:00',
  });
  console.log('[db] Using MariaDB');
} else {
  // Use SQLite
  db = await open({
    filename: dbPath,
    driver: sqlite3.Database
  });
  console.log(`[db] Using SQLite: ${dbPath}`);
}

export default db;
