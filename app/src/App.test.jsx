import { renderToStaticMarkup } from 'react-dom/server'
import { expect, test } from 'vitest'
import App from './App.jsx'

test('renders the heading', () => {
  expect(renderToStaticMarkup(<App />)).toContain('<h1>tf-app-cicd</h1>')
})
