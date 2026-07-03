/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{js,jsx}'],
  theme: {
    extend: {
      colors: {
        bg: '#0b0e14',
        card: '#141a24',
        accent: '#2a9d9d'
      },
      boxShadow: {
        card: '0 18px 45px rgba(0, 0, 0, 0.24)'
      }
    }
  },
  plugins: []
}
