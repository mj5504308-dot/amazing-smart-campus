/* Zero-cost, source-grounded School Materials Tutor.
   Searches only published learning content returned by the authenticated
   get_published_learning_content() RPC. No external AI provider; no question storage. */
(() => {
  const form = document.getElementById("aiTutorForm");
  const questionInput = document.getElementById("aiTutorQuestion");
  const status = document.getElementById("aiTutorStatus");
  const results = document.getElementById("aiTutorResults");
  const submit = document.getElementById("aiTutorSubmit");
  if (!form || !questionInput || !status || !results || !submit) return;

  const stopWords = new Set(["the","and","for","with","that","this","what","when","where","which","who","why","how","from","into","about","your","you","are","was","were","can","could","would","should","does","did","have","has","had","explain","please","help","understand","understanding"]);
  const words = value => String(value || "").toLowerCase().match(/[a-z0-9]{3,}/g) || [];
  const uniqueTerms = value => [...new Set(words(value).filter(word => !stopWords.has(word)))];

  function makeResultCard(item, questionTerms) {
    const card = document.createElement("article");
    card.className = "item";
    card.style.marginTop = "9px";
    const heading = document.createElement("strong");
    heading.textContent = item.title || item.topic || "Published school material";
    const meta = document.createElement("p");
    meta.className = "muted";
    meta.textContent = [item.class_name, item.subject_name, item.term_name, item.academic_year].filter(Boolean).join(" · ");
    const body = String(item.body || item.topic || "");
    const corpus = body.toLowerCase();
    let matchAt = -1;
    for (const term of questionTerms) {
      const at = corpus.indexOf(term);
      if (at >= 0 && (matchAt < 0 || at < matchAt)) matchAt = at;
    }
    let excerpt = body.trim();
    if (excerpt.length > 650) {
      const start = Math.max(0, (matchAt < 0 ? 0 : matchAt - 180));
      excerpt = (start ? "… " : "") + excerpt.slice(start, start + 650).trim() + (start + 650 < body.length ? " …" : "");
    }
    const paragraph = document.createElement("p");
    paragraph.textContent = excerpt || "This published resource has no text preview. Open the Learning Hub and ask your teacher for the full material.";
    card.append(heading, meta, paragraph);
    return card;
  }

  form.addEventListener("submit", async event => {
    event.preventDefault();
    results.replaceChildren();
    const question = questionInput.value.trim();
    if (question.length < 3 || question.length > 800) {
      status.textContent = "Please enter a question between 3 and 800 characters.";
      return;
    }
    const supabase = window.schoolSupabase;
    const profile = window.schoolProfile;
    if (!supabase || !profile || profile.role !== "student" || profile.is_active !== true) {
      status.textContent = "Please sign in with your active student account to search approved school materials.";
      return;
    }
    const subject = document.getElementById("hubSubject")?.value || "";
    const className = document.getElementById("hubClass")?.value || "";
    const terms = uniqueTerms(question);
    if (!terms.length) {
      status.textContent = "Please add a few subject words to your question so the tutor can find relevant notes.";
      return;
    }
    submit.disabled = true;
    submit.textContent = "Searching approved materials…";
    status.textContent = "Checking the teacher-published materials available to your student account. Your question is not saved.";
    try {
      const { data, error } = await supabase.rpc("get_published_learning_content");
      if (error) throw error;
      const resources = Array.isArray(data) ? data : [];
      const selected = resources.filter(item =>
        String(item.subject_name || "").trim().toLowerCase() === subject.trim().toLowerCase()
      );
      const ranked = selected.map(item => {
        const corpus = [item.title, item.topic, item.body, JSON.stringify(item.question_data || {})].join(" ").toLowerCase();
        const score = terms.reduce((total, term) => total + (corpus.includes(term) ? 1 : 0), 0);
        return { item, score };
      }).filter(entry => entry.score > 0).sort((a,b) => b.score-a.score).slice(0,3);
      if (!selected.length) {
        status.textContent = "No teacher-published " + subject + " materials are currently available to this student account. Please check the selected class or ask your teacher to publish a resource.";
      } else if (!ranked.length) {
        status.textContent = "I couldn't find a close match in the published " + subject + " materials. You can send this question to your subject teacher for review.";
        const askForm = document.getElementById("studentQuestionForm");
        const askInput = document.getElementById("studentQuestionText");
        if (askForm && askInput) { askInput.value = question; askForm.classList.remove("hidden"); }
      } else {
        status.textContent = "Found " + ranked.length + " relevant approved resource" + (ranked.length === 1 ? "" : "s") + " for " + className + " · " + subject + ". These are source excerpts, not AI-generated answers.";
        ranked.forEach(entry => results.appendChild(makeResultCard(entry.item, terms)));
        const reminder = document.createElement("p");
        reminder.className = "muted";
        reminder.style.marginTop = "10px";
        reminder.textContent = "Use the material to study the topic. If it does not answer your question, ask your teacher for clarification.";
        results.appendChild(reminder);
      }
    } catch (error) {
      status.textContent = "The approved-material search could not load. Please check your connection or ask the school administrator to verify the Learning Hub setup.";
    } finally {
      submit.disabled = false;
      submit.textContent = "Search approved materials";
    }
  });
})();