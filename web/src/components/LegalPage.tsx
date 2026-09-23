import { ShieldCheck } from "lucide-react"

function Prose({ children }: { children: React.ReactNode }) {
  return (
    <div className="space-y-4 text-sm leading-relaxed text-muted-foreground">
      {children}
    </div>
  )
}

export default function LegalPage() {
  return (
    <div className="dashboard min-h-screen bg-background text-foreground">
      <header className="border-b border-white/10 px-6 py-4">
        <div className="mx-auto max-w-5xl">
          <a href="#/" className="inline-flex items-center gap-2 text-white" aria-label="Bias home">
            <span className="flex size-7 items-center justify-center rounded-md bg-white text-neutral-900">
              <ShieldCheck className="size-4" />
            </span>
            <span className="text-base font-semibold tracking-tight">Bias &mdash; Legal</span>
          </a>
        </div>
      </header>

      <main className="mx-auto max-w-3xl px-6 py-10">
        <div className="space-y-12">
          <div>
            <h1 className="text-2xl font-bold tracking-tight text-white">Privacy Policy &amp; Terms of Service</h1>
            <p className="mt-1 text-sm text-muted-foreground">Last updated: August 30, 2026</p>
          </div>

          {/* Privacy Policy */}
          <div className="space-y-6 border-b border-white/10 pb-10">
            <h2 className="text-xl font-semibold text-white">Privacy Policy</h2>
            <Prose>
              <section>
                <h3 className="text-base font-semibold text-white">1. Introduction</h3>
                <p>
                  This Privacy Policy explains how Bias ("we", "us", or "our") collects, uses, discloses, and safeguards
                  your information when you use our website, dashboard, and obfuscation services (collectively, the
                  "Service"). By accessing or using the Service, you agree to the practices described in this policy.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">2. Information We Collect</h3>
                <ul className="list-disc space-y-1 pl-5">
                  <li>
                    <span className="text-white/90">Account information.</span> When you register, we collect your email
                    address and a password (stored only as a securely hashed credential by our authentication provider).
                  </li>
                  <li>
                    <span className="text-white/90">Obfuscation content.</span> The Lua source scripts you submit for
                    obfuscation, along with the resulting output. We process this content solely to provide the Service.
                  </li>
                  <li>
                    <span className="text-white/90">Transaction &amp; Billing data.</span> Purchase history for plans and top-up
                    tokens, including token counts, purchase amounts, and timestamps.
                  </li>
                  <li>
                    <span className="text-white/90">Usage data.</span> We track obfuscation request counts and character
                    usage to enforce plan limits and display your usage.
                  </li>
                  <li>
                    <span className="text-white/90">Technical data.</span> We may collect IP addresses, browser type, and
                    device information to operate, secure, and improve the Service.
                  </li>
                </ul>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">3. How We Use Your Information</h3>
                <p>
                  We use your information to: provide and maintain the Service; process transactions and manage your account;
                  enforce usage limits and plans; secure your account; respond to your requests; and improve, analyze, and protect the Service.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">4. Legal Bases for Processing</h3>
                <p>
                  We process personal data on the basis of contract (to provide the Service you request), legitimate
                  interests (security, fraud prevention, and service improvement), and consent (where required by law).
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">5. How We Share Information</h3>
                <p>
                  We do not sell your personal information. We share data only with trusted service providers who help
                  operate the Service — including our authentication and database provider (Supabase) and our hosting/CDN
                  provider (Cloudflare) — under contractual obligations to protect your data. We may disclose information
                  where required by law or to protect our rights and users.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">6. Cookies and Local Storage</h3>
                <p>
                  The Service uses browser local storage to persist your authentication session so you stay signed in. We do
                  not use third-party advertising cookies.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">7. Data Security</h3>
                <p>
                  We implement appropriate technical and organizational measures to protect your data, including encryption
                  in transit (TLS), restricted access, and password hashing. No method of transmission or storage is
                  completely secure, and we cannot guarantee absolute security.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">8. Data Retention</h3>
                <p>
                  We retain account and usage data for as long as your account is active or as needed to provide the
                  Service, comply with legal obligations, resolve disputes, and enforce agreements. You may request deletion
                  of your data at any time.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">9. Your Rights and Choices</h3>
                <p>
                  Depending on your jurisdiction, you may have the right to access, correct, delete, or port your personal
                  data, to object to or restrict certain processing, and to withdraw consent. To exercise these rights,
                  contact us using the details below.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">10. Children's Privacy</h3>
                <p>
                  The Service is not directed to individuals under the age of 13 (or the applicable age of consent in your
                  jurisdiction). We do not knowingly collect personal information from children. If you believe a child has
                  provided us with personal information, please contact us and we will delete it.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">11. International Data Transfers</h3>
                <p>
                  Your information may be processed and stored in countries other than your own, including through our
                  hosting and authentication providers. We take steps to ensure such transfers are lawful and your data
                  remains protected.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">12. Changes to This Policy</h3>
                <p>
                  We may update this Privacy Policy from time to time. We will notify you of material changes by posting the
                  updated policy on the Service with a new "Last updated" date. Continued use of the Service after changes
                  constitutes acceptance.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">13. Contact Us</h3>
                <p>
                  If you have questions about this Privacy Policy or your data, please contact us at the support email address
                  associated with the Service.
                </p>
              </section>
            </Prose>
          </div>

          {/* Terms of Service */}
          <div className="space-y-6 border-b border-white/10 pb-10">
            <h2 className="text-xl font-semibold text-white">Terms of Service</h2>
            <Prose>
              <section>
                <h3 className="text-base font-semibold text-white">1. Agreement to Terms</h3>
                <p>
                  By creating an account, accessing, or using the Service, you agree to be bound by these Terms of Service.
                  If you do not agree to all of these terms, you may not access or use the Service.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">2. Account Registration and Security</h3>
                <p>
                  You must be at least 13 years old (or the minimum legal age in your jurisdiction) to create an account. You are
                  responsible for maintaining the confidentiality of your account credentials and for all activities that occur
                  under your account. You agree to notify us immediately of any unauthorized access to or use of your account.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">3. Acceptable Use Policy (AUP)</h3>
                <p>You agree not to use the Service to:</p>
                <ul className="list-disc space-y-1 pl-5">
                  <li>Obfuscate malicious code, malware, viruses, trojans, ransomware, or keyloggers;</li>
                  <li>Generate unauthorized exploit loaders or cheat software designed to violate third-party terms of service (including Roblox Terms of Service);</li>
                  <li>Reverse engineer, decompile, or attempt to extract source code or proprietary algorithms from the Bias engine or compiler;</li>
                  <li>Resell, sublicense, or redistribute the Service or API access without prior written permission;</li>
                  <li>Attempt to bypass rate limits, quota controls, character limits, or authorization checks.</li>
                </ul>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">4. Subscriptions, Payments &amp; Refunds</h3>
                <p>
                  Certain features, obfuscation quotas, and API access require a paid subscription or purchase of top-up tokens.
                  All prices are displayed in USD. Subscriptions recur monthly until cancelled. All sales of subscription plans
                  and top-up tokens are final and non-refundable, except where required by mandatory applicable consumer protection law.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">5. Intellectual Property Rights</h3>
                <p>
                  You retain all rights, title, and ownership in and to the original source code scripts you submit to the Service
                  and the resulting obfuscated output scripts generated for you. Bias retains all rights, title, and interest in
                  and to the Bias obfuscation engine, VM design, compiler pipeline, web interface, and trademarks.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">6. Disclaimer of Warranties</h3>
                <p>
                  THE SERVICE IS PROVIDED ON AN "AS IS" AND "AS AVAILABLE" BASIS WITHOUT WARRANTIES OF ANY KIND, EITHER EXPRESS OR
                  IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE, OR
                  NON-INFRINGEMENT. WE DO NOT WARRANT THAT THE SERVICE WILL BE UNINTERRUPTED, ERROR-FREE, OR SECURE.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">7. Limitation of Liability</h3>
                <p>
                  TO THE MAXIMUM EXTENT PERMITTED BY APPLICABLE LAW, IN NO EVENT SHALL BIAS, ITS OPERATORS, OR SUPPLIERS BE LIABLE
                  FOR ANY INDIRECT, INCIDENTAL, SPECIAL, CONSEQUENTIAL, OR PUNATIVE DAMAGES, OR ANY LOSS OF PROFITS OR REVENUE.
                  OUR TOTAL AGGREGATE LIABILITY SHALL NOT EXCEED THE AMOUNT PAID BY YOU TO BIAS IN THE TWELVE (12) MONTHS
                  PRECEDING THE CLAIM OR $100 USD, WHICHEVER IS GREATER.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">8. Termination</h3>
                <p>
                  We reserve the right to suspend or terminate your access to the Service at any time, with or without notice,
                  for violations of these Terms of Service or for conduct that we determine to be harmful to the Service or other users.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">9. Governing Law</h3>
                <p>
                  These Terms shall be governed by and construed in accordance with applicable laws, without regard to its conflict
                  of law provisions.
                </p>
              </section>

              <section>
                <h3 className="text-base font-semibold text-white">10. Contact</h3>
                <p>
                  For questions regarding these Terms of Service, please contact support via the official service channels.
                </p>
              </section>
            </Prose>
          </div>
        </div>
      </main>
    </div>
  )
}
