const express = require('express');
const _ = require('lodash');
const sqlite3 = require('sqlite3');

const app = express();
const db = new sqlite3.Database(':memory:');

// Injected from Azure Key Vault (pipeline) or App Service settings - never hard-code it.
const API_KEY = process.env.API_KEY;

db.serialize(() => {
  db.run('CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT)');
  db.run("INSERT INTO users (name) VALUES ('alice'), ('bob')");
});

app.get('/', (req, res) => {
  res.json({ status: 'ok', keyConfigured: Boolean(API_KEY) });
});

// LAB FINDING (SAST): SQL injection - user input concatenated into the query.
// Fix: db.all('SELECT * FROM users WHERE name = ?', [req.query.name], ...)
app.get('/user', (req, res) => {
  const sql = "SELECT * FROM users WHERE name = '" + req.query.name + "'";
  db.all(sql, (err, rows) => {
    if (err) return res.status(500).send(err.message);
    res.json(rows);
  });
});

// LAB FINDING (SAST): reflected XSS - user input written straight into HTML.
// Fix: escape with _.escape(req.query.name)
app.get('/hello', (req, res) => {
  res.send('<h1>Hello ' + req.query.name + '</h1>');
});

// Uses the old lodash (SCA finding: prototype pollution in lodash < 4.17.21).
app.get('/merge', (req, res) => {
  res.json(_.merge({}, JSON.parse(req.query.data || '{}')));
});

const port = process.env.PORT || 3000;
app.listen(port, () => console.log('Listening on ' + port));
