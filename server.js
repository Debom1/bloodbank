require('dotenv').config();
const express = require('express');
const path = require('path');
const app = express();

// Middleware
app.use(express.json());
app.use(express.urlencoded({ extended: true }));
app.use(express.static(path.join(__dirname, 'public')));
app.set('view engine', 'ejs');
app.set('views', path.join(__dirname, 'views'));

// Routes
app.use('/api/donors',    require('./routes/donors'));
app.use('/api/donations', require('./routes/donations'));
app.use('/api/requests',  require('./routes/requests'));
app.use('/api/hospitals', require('./routes/hospitals'));
app.use('/api/dashboard', require('./routes/dashboard'));
app.use('/api/patients',  require('./routes/patients'));

// Serve the single-page frontend for all non-API routes
app.get('*', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'index.html'));
});

// Global error handler
app.use((err, req, res, next) => {
  console.error(err.stack);
  res.status(500).json({ error: err.message || 'Internal Server Error' });
});

const PORT = process.env.PORT || 3000;
app.listen(PORT, () => {
  console.log(`🩸 Blood Bank Server running at http://localhost:${PORT}`);
});
