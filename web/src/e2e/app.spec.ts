import { expect, test } from "@playwright/test"

test("landing page renders and get started routes to auth when logged out", async ({ page }) => {
  await page.goto("/")
  await expect(page.getByRole("heading", { name: "Next-generation Luau obfuscation" })).toBeVisible()
  const getStarted = page.getByRole("link", { name: "Get started" }).first()
  await expect(getStarted).toHaveAttribute("href", "#/auth")
})

test("auth page renders the sign in form with a password visibility toggle", async ({ page }) => {
  await page.goto("/#/auth")
  await expect(page.getByRole("heading", { name: "Welcome back" })).toBeVisible()
  await expect(page.getByPlaceholder("you@example.com")).toBeVisible()

  const password = page.locator("#auth-password")
  await expect(password).toHaveAttribute("type", "password")
  await page.getByRole("button", { name: "Show password" }).click()
  await expect(password).toHaveAttribute("type", "text")
  await page.getByRole("button", { name: "Hide password" }).click()
  await expect(password).toHaveAttribute("type", "password")
})

test("dashboard routes redirect to auth when logged out", async ({ page }) => {
  await page.goto("/#/dashboard/overview")
  await expect(page.getByRole("heading", { name: "Welcome back" })).toBeVisible({ timeout: 10000 })

  await page.goto("/#/dashboard/studio")
  await expect(page.getByRole("heading", { name: "Welcome back" })).toBeVisible({ timeout: 10000 })
})
