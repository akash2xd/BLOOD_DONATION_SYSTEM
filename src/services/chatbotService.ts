import { supabase } from '../lib/supabase';
import { getChatbotResponse } from './groqService';

// Define types for chatbot knowledge
export interface ChatbotKnowledge {
  id: string;
  category: string;
  title: string;
  content: string;
  keywords?: string[];
  relevance?: number;
}

// Define types for chat messages
export interface ChatMessage {
  role: 'user' | 'assistant' | 'system';
  content: string;
  timestamp?: Date;
}

/**
 * Search for relevant knowledge in the chatbot knowledge base
 */
export const searchKnowledge = async (query: string): Promise<ChatbotKnowledge[]> => {
  try {
    const { data, error } = await supabase
      .rpc('search_chatbot_knowledge', { search_query: query });

    if (error) {
      console.error('Error searching knowledge:', error);
      return [];
    }

    return data || [];
  } catch (error) {
    console.error('Error in searchKnowledge:', error);
    return [];
  }
};

/**
 * Generate a response using the Groq API based on the user query and relevant knowledge
 */
export const generateResponse = async (
  messages: ChatMessage[],
  query: string
): Promise<string> => {
  try {
    // Filter out system messages and format messages for groqService
    const formattedMessages = messages
      .filter(msg => msg.role === 'user' || msg.role === 'assistant')
      .map(msg => ({
        role: msg.role as 'user' | 'assistant',
        content: msg.content
      }));
    
    // Get response from Groq API via the groqService
    const response = await getChatbotResponse(query, formattedMessages);
    
    return response.text;
  } catch (error) {
    console.error('Error generating response:', error);
    return 'I apologize, but I encountered an error while processing your request. Please try again later.';
  }
};

/**
 * Add new knowledge to the chatbot knowledge base (admin function)
 */
export const addKnowledge = async (knowledge: Omit<ChatbotKnowledge, 'id'>): Promise<ChatbotKnowledge | null> => {
  try {
    const { data, error } = await supabase
      .from('chatbot_knowledge')
      .insert([knowledge])
      .select();

    if (error) {
      console.error('Error adding knowledge:', error);
      return null;
    }

    return data[0] || null;
  } catch (error) {
    console.error('Error in addKnowledge:', error);
    return null;
  }
};

/**
 * Update existing knowledge in the chatbot knowledge base (admin function)
 */
export const updateKnowledge = async (id: string, knowledge: Partial<Omit<ChatbotKnowledge, 'id'>>): Promise<boolean> => {
  try {
    const { error } = await supabase
      .from('chatbot_knowledge')
      .update(knowledge)
      .eq('id', id);

    if (error) {
      console.error('Error updating knowledge:', error);
      return false;
    }

    return true;
  } catch (error) {
    console.error('Error in updateKnowledge:', error);
    return false;
  }
};

/**
 * Delete knowledge from the chatbot knowledge base (admin function)
 */
export const deleteKnowledge = async (id: string): Promise<boolean> => {
  try {
    const { error } = await supabase
      .from('chatbot_knowledge')
      .delete()
      .eq('id', id);

    if (error) {
      console.error('Error deleting knowledge:', error);
      return false;
    }

    return true;
  } catch (error) {
    console.error('Error in deleteKnowledge:', error);
    return false;
  }
}; 