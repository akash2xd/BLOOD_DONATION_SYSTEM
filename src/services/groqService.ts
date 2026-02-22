import { supabase } from '../lib/supabase';

// Define types
interface ChatMessage {
  role: 'user' | 'assistant' | 'system';
  content: string;
}

interface ChatCompletionResponse {
  choices: {
    message: {
      content: string;
    };
  }[];
}

interface KnowledgeItem {
  category: string;
  title: string;
  content: string;
}

// Get knowledge for a specific query
async function getRelevantKnowledge(query: string): Promise<string> {
  try {
    // Use the database function we created to search knowledge
    const { data, error } = await supabase.rpc('search_chatbot_knowledge', {
      search_query: query
    });

    if (error) {
      console.error('Error fetching knowledge:', error);
      return '';
    }

    // Format the knowledge into a string, prioritizing by relevance
    let knowledgeString = '';
    if (data && data.length > 0) {
      // Sort by relevance if not already sorted
      const sortedData = [...data].sort((a, b) => b.relevance - a.relevance);
      
      // Take only the most relevant items (limit to avoid token issues)
      const topItems = sortedData.slice(0, 5);
      
      topItems.forEach((item) => {
        knowledgeString += `## ${item.title}\n${item.content}\n\n`;
      });
    }

    return knowledgeString;
  } catch (error) {
    console.error('Error in getRelevantKnowledge:', error);
    return '';
  }
}

// Get all navigation paths
async function getNavigationPaths(): Promise<string> {
  try {
    const { data, error } = await supabase
      .from('chatbot_knowledge')
      .select('content')
      .eq('category', 'navigation')
      .single();

    if (error || !data) {
      console.error('Error fetching navigation paths:', error);
      return '';
    }

    return data.content;
  } catch (error) {
    console.error('Error in getNavigationPaths:', error);
    return '';
  }
}

// Check if the user's message indicates navigation intent
function detectNavigationIntent(message: string): { hasIntent: boolean; path?: string } {
  const navigationTerms = [
    'go to', 'take me to', 'navigate to', 'show me', 'open', 'visit', 'access'
  ];
  
  const lowerMessage = message.toLowerCase();
  const hasNavigationTerm = navigationTerms.some(term => lowerMessage.includes(term));
  
  if (!hasNavigationTerm) {
    return { hasIntent: false };
  }
  
  // Map common phrases to paths
  const pathMappings = [
    { keywords: ['dashboard', 'my account'], path: '/dashboard' },
    { keywords: ['emergency', 'urgent', 'request blood'], path: '/emergency' },
    { keywords: ['find donor', 'search donor', 'donors near'], path: '/find-donors' },
    { keywords: ['camp', 'donation camp'], path: '/donation-camps' },
    { keywords: ['schedule', 'appointment', 'book donation'], path: '/schedule-donation' },
    { keywords: ['chat', 'community chat', 'message'], path: '/community-chat' },
    { keywords: ['about', 'about us'], path: '/about' },
    { keywords: ['how it works', 'how does it work'], path: '/how-it-works' }
  ];
  
  for (const mapping of pathMappings) {
    if (mapping.keywords.some(keyword => lowerMessage.includes(keyword))) {
      return { hasIntent: true, path: mapping.path };
    }
  }
  
  return { hasIntent: false };
}

// Call Groq API
async function callGroqAPI(messages: ChatMessage[]): Promise<string> {
  try {
    // Vite uses import.meta.env instead of process.env
    const apiKey = import.meta.env.VITE_GROQ_API_KEY;
    
    if (!apiKey) {
      console.error('Groq API key is not defined in environment variables');
      return "I'm having trouble connecting to my brain. Please try again later.";
    }
    
    const response = await fetch('https://api.groq.com/openai/v1/chat/completions', {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${apiKey}`,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({
        model: 'meta-llama/llama-4-scout-17b-16e-instruct',
        messages: messages,
        temperature: 0.7,
        max_tokens: 500,
        top_p: 1,
        stream: false
      })
    });
    
    if (!response.ok) {
      const errorData = await response.json();
      console.error('Groq API error:', errorData);
      return "I'm having trouble generating a response right now. Please try again later.";
    }
    
    const data = await response.json() as ChatCompletionResponse;
    return data.choices[0]?.message?.content || "I couldn't generate a response. Please try again.";
    
  } catch (error) {
    console.error('Error calling Groq API:', error);
    return "I encountered an error while trying to generate a response. Please try again later.";
  }
}

// Main function to get chatbot response
export async function getChatbotResponse(
  userMessage: string, 
  conversationHistory: { role: 'user' | 'assistant'; content: string }[] = []
): Promise<{ text: string; navigation?: string }> {
  try {
    // Check for navigation intent
    const navigationIntent = detectNavigationIntent(userMessage);
    if (navigationIntent.hasIntent && navigationIntent.path) {
      return { 
        text: `I'll take you to the ${navigationIntent.path.replace('/', '')} page.`,
        navigation: navigationIntent.path
      };
    }
    
    // Get knowledge relevant to the user's query
    const relevantKnowledge = await getRelevantKnowledge(userMessage);
    
    // Get navigation paths for context
    const navigationPaths = await getNavigationPaths();
    
    // Create system message with context
    const systemMessage: ChatMessage = {
      role: 'system',
      content: `You are the LifeLink Assistant, a helpful AI for the LifeLink blood donation management platform.
      
      USE THE FOLLOWING INFORMATION TO ANSWER USER QUESTIONS:
      
      ${relevantKnowledge}
      
      NAVIGATION OPTIONS:
      ${navigationPaths}
      
      GUIDELINES:
      1. Answer questions based on the knowledge provided.
      2. If you don't know the answer, admit that you don't know rather than making up information.
      3. Keep responses friendly, helpful, and concise.
      4. If the user is asking about navigating to a specific page, suggest the appropriate route.
      5. For medical advice beyond blood donation basics, recommend consulting a healthcare professional.
      `
    };
    
    // Format conversation history for the API
    const apiMessages: ChatMessage[] = [systemMessage];
    
    // Add a limited conversation history (last 4 messages to save tokens)
    const recentHistory = conversationHistory.slice(-4);
    recentHistory.forEach(msg => {
      apiMessages.push({
        role: msg.role,
        content: msg.content
      });
    });
    
    // Add the current user message
    apiMessages.push({
      role: 'user',
      content: userMessage
    });
    
    // Call Groq API
    const response = await callGroqAPI(apiMessages);
    
    // Check if the response contains navigation suggestions
    const extractedNavigation = extractNavigationPath(response);
    
    return {
      text: response,
      ...(extractedNavigation && { navigation: extractedNavigation })
    };
  } catch (error) {
    console.error('Error in getChatbotResponse:', error);
    return { text: "I'm having trouble processing your request. Please try again later." };
  }
}

// Helper function to extract navigation path from AI response
function extractNavigationPath(response: string): string | undefined {
  // Common patterns for navigation suggestions in AI responses
  const patterns = [
    /you can go to \/([a-z-]+)/i,
    /navigate to \/([a-z-]+)/i,
    /visit \/([a-z-]+)/i,
    /at \/([a-z-]+)/i,
    /the ([a-z-]+) page/i
  ];
  
  for (const pattern of patterns) {
    const match = response.match(pattern);
    if (match && match[1]) {
      // Convert "the X page" format to "/x"
      if (pattern.toString().includes('page')) {
        return `/${match[1].toLowerCase()}`;
      }
      return `/${match[1]}`;
    }
  }
  
  // Check for specific keywords
  const pageKeywords = [
    { keyword: 'emergency', path: '/emergency' },
    { keyword: 'find donor', path: '/find-donors' },
    { keyword: 'donation camp', path: '/donation-camps' },
    { keyword: 'schedule', path: '/schedule-donation' },
    { keyword: 'community chat', path: '/community-chat' },
    { keyword: 'dashboard', path: '/dashboard' },
    { keyword: 'about', path: '/about' },
    { keyword: 'how it works', path: '/how-it-works' }
  ];
  
  for (const { keyword, path } of pageKeywords) {
    if (response.toLowerCase().includes(keyword) && 
        (response.toLowerCase().includes('page') || 
         response.toLowerCase().includes('section') || 
         response.toLowerCase().includes('go to'))) {
      return path;
    }
  }
  
  return undefined;
} 
