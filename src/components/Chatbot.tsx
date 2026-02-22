import React, { useState, useRef, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { generateResponse, ChatMessage } from '../services/chatbotService';

const Chatbot: React.FC = () => {
  const [isOpen, setIsOpen] = useState(false);
  const [messages, setMessages] = useState<ChatMessage[]>([
    {
      role: 'assistant',
      content: 'Hello! I\'m the LifeLink Assistant. How can I help you with blood donation today?',
      timestamp: new Date()
    }
  ]);
  const [input, setInput] = useState('');
  const [loading, setLoading] = useState(false);
  const messagesEndRef = useRef<HTMLDivElement>(null);
  const navigate = useNavigate();
  
  // Scroll to bottom of messages when new messages are added
  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ behavior: 'smooth' });
  }, [messages]);
  
  const handleToggle = () => {
    setIsOpen(!isOpen);
  };
  
  const handleInputChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    setInput(e.target.value);
  };
  
  const handleKeyPress = (e: React.KeyboardEvent) => {
    if (e.key === 'Enter' && !e.shiftKey && input.trim()) {
      e.preventDefault();
      handleSend();
    }
  };
  
  const handleSend = async () => {
    if (!input.trim()) return;
    
    // Add user message to chat
    const userMessage: ChatMessage = {
      role: 'user',
      content: input.trim(),
      timestamp: new Date()
    };
    
    // Check if the user message directly requests navigation
    const directNavigation = checkForNavigation(userMessage.content);
    
    setMessages(prev => [...prev, userMessage]);
    setInput('');
    setLoading(true);
    
    // If direct navigation is detected, add a response and navigate
    if (directNavigation.shouldNavigate) {
      const pageName = directNavigation.path.replace('/', '');
      const assistantMessage: ChatMessage = {
        role: 'assistant',
        content: `I'll take you to the ${pageName} page right away.`,
        timestamp: new Date()
      };
      
      setMessages(prev => [...prev, assistantMessage]);
      
      setTimeout(() => {
        setIsOpen(false);
        navigate(directNavigation.path);
      }, 1000);
      
      setLoading(false);
      return;
    }
    
    // Otherwise continue with normal processing
    try {
      // Get response from chatbot service
      const response = await generateResponse(
        [...messages, userMessage], 
        userMessage.content
      );
      
      // Check if response contains navigation command
      const navigationCheck = checkForNavigation(response);
      
      // Add assistant message to chat
      const assistantMessage: ChatMessage = {
        role: 'assistant',
        content: response,
        timestamp: new Date()
      };
      
      setMessages(prev => [...prev, assistantMessage]);
      
      // If navigation was detected, redirect after a short delay
      if (navigationCheck.shouldNavigate) {
        setTimeout(() => {
          setIsOpen(false);
          navigate(navigationCheck.path);
        }, 1000);
      }
    } catch (error) {
      console.error('Error getting chatbot response:', error);
      setMessages(prev => [
        ...prev, 
        {
          role: 'assistant',
          content: 'Sorry, I encountered an error while processing your request. Please try again.',
          timestamp: new Date()
        }
      ]);
    } finally {
      setLoading(false);
    }
  };
  
  // Check if the bot response contains navigation instructions
  const checkForNavigation = (response: string): { shouldNavigate: boolean; path: string } => {
    // First check user query for direct navigation intent
    const lastUserMessage = messages[messages.length - 1]?.content.toLowerCase() || '';
    
    // Check for direct navigation commands in user input
    const directNavigationPatterns = [
      { regex: /go to (.*?)( page)?/i, keywordBased: true },
      { regex: /take me to (.*?)( page)?/i, keywordBased: true },
      { regex: /navigate to (.*?)( page)?/i, keywordBased: true },
      { regex: /open (.*?)( page)?/i, keywordBased: true },
      { regex: /show me (.*?)( page)?/i, keywordBased: true },
      { regex: /i want to (.*blood donation|donate blood|schedule|book|make appointment)/i, path: '/schedule-donation' },
      { regex: /i need (emergency|urgent) (blood|help)/i, path: '/emergency' },
      { regex: /find (donors|blood donors)/i, path: '/find-donors' },
      { regex: /view my dashboard/i, path: '/dashboard' },
      { regex: /show donation camps/i, path: '/donation-camps' },
      { regex: /community chat/i, path: '/community-chat' },
    ];
    
    // Direct path mapping for common requests
    const directPathKeywords = [
      { keywords: ['emergency', 'urgent request', 'need blood urgently'], path: '/emergency' },
      { keywords: ['find donors', 'search donors', 'locate donors'], path: '/find-donors' },
      { keywords: ['donation camps', 'blood camps', 'donation centers'], path: '/donation-camps' },
      { keywords: ['schedule donation', 'book appointment', 'donate blood', 'make donation'], path: '/schedule-donation' },
      { keywords: ['community chat', 'chat room'], path: '/community-chat' },
      { keywords: ['dashboard', 'my account', 'profile'], path: '/dashboard' },
      { keywords: ['about', 'about page'], path: '/about' },
      { keywords: ['how it works', 'process'], path: '/how-it-works' },
    ];
    
    // Check for direct navigation patterns in user message
    for (const pattern of directNavigationPatterns) {
      const match = lastUserMessage.match(pattern.regex);
      if (match) {
        if (pattern.path) {
          return { shouldNavigate: true, path: pattern.path };
        }
        
        if (pattern.keywordBased && match[1]) {
          const requestedPage = match[1].trim().toLowerCase();
          
          // Try to match the extracted page name with our known pages
          for (const mapping of directPathKeywords) {
            if (mapping.keywords.some(keyword => requestedPage.includes(keyword.toLowerCase()))) {
              return { shouldNavigate: true, path: mapping.path };
            }
          }
        }
      }
    }
    
    // Then check assistant response for navigation suggestions
    const responseNavigationPatterns = [
      { regex: /I(?:'ll|'d be happy to)? (?:can |will |could |should )?take you to the ([a-z-]+) page/i, pathPrefix: '/' },
      { regex: /you can go to \/([a-z-]+)/i, pathPrefix: '/' },
      { regex: /visit \/([a-z-]+)/i, pathPrefix: '/' },
      { regex: /navigate to the ([a-z-]+)/i, pathPrefix: '/' },
      { regex: /I(?:'ll|'d be happy to)? (?:can |will |could |should )?redirect you to(?: the)? ([a-z-]+)/i, pathPrefix: '/' },
      { regex: /you(?:'ll| will) find(?: this| that| it)? (?:on|in) the ([a-z-]+) page/i, pathPrefix: '/' },
    ];
    
    for (const pattern of responseNavigationPatterns) {
      const match = response.match(pattern.regex);
      if (match && match[1]) {
        const path = match[1].trim().toLowerCase().replace(/\s+/g, '-');
        return { shouldNavigate: true, path: `${pattern.pathPrefix}${path}` };
      }
    }
    
    // Check for specific page mentions in the response combined with navigation intent
    const navigationIntentTerms = ['go to', 'navigate to', 'take you to', 'redirect to', 'visit', 'access'];
    const hasNavigationIntent = navigationIntentTerms.some(term => 
      response.toLowerCase().includes(term)
    );
    
    if (hasNavigationIntent) {
      const lowerResponse = response.toLowerCase();
      
      for (const { keywords, path } of directPathKeywords) {
        for (const keyword of keywords) {
          if (lowerResponse.includes(keyword.toLowerCase())) {
            return { shouldNavigate: true, path };
          }
        }
      }
    }
    
    // If there is a clear mention of a page in the response, consider it navigation even without explicit intent
    const pageKeywords = [
      { keyword: 'emergency request', path: '/emergency' },
      { keyword: 'find donors', path: '/find-donors' },
      { keyword: 'donation camp', path: '/donation-camps' },
      { keyword: 'schedule donation', path: '/schedule-donation' },
      { keyword: 'book appointment', path: '/schedule-donation' },
      { keyword: 'community chat', path: '/community-chat' },
    ];
    
    const lowerResponse = response.toLowerCase();
    
    for (const { keyword, path } of pageKeywords) {
      // Check if response contains both the keyword and suggests an action
      if (lowerResponse.includes(keyword) && 
          (lowerResponse.includes('you can') || 
           lowerResponse.includes('please visit') || 
           lowerResponse.includes('available at') ||
           lowerResponse.includes('through the') ||
           lowerResponse.includes('using the'))) {
        return { shouldNavigate: true, path };
      }
    }
    
    return { shouldNavigate: false, path: '' };
  };

  const chatbotStyles = {
    chatButton: {
      position: 'fixed' as const,
      bottom: '24px',
      right: '24px',
      width: '50px',
      height: '50px',
      borderRadius: '50%',
      backgroundColor: '#e53e3e',
      color: 'white',
      border: 'none',
      cursor: 'pointer',
      display: 'flex',
      justifyContent: 'center',
      alignItems: 'center',
      boxShadow: '0 4px 6px rgba(0, 0, 0, 0.1)',
      zIndex: 1000,
    },
    chatContainer: {
      position: 'fixed' as const,
      bottom: '80px',
      right: '24px',
      width: '350px',
      height: '500px',
      backgroundColor: 'white',
      borderRadius: '12px',
      boxShadow: '0 4px 12px rgba(0, 0, 0, 0.15)',
      display: isOpen ? 'flex' : 'none',
      flexDirection: 'column' as const,
      overflow: 'hidden',
      zIndex: 1000,
    },
    chatHeader: {
      backgroundColor: '#e53e3e',
      color: 'white',
      padding: '12px 16px',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'space-between',
    },
    logoContainer: {
      display: 'flex',
      alignItems: 'center',
    },
    logo: {
      width: '24px',
      height: '24px',
      borderRadius: '50%',
      marginRight: '8px',
      backgroundColor: 'white',
    },
    title: {
      margin: 0,
      fontSize: '16px',
      fontWeight: 'bold',
    },
    closeButton: {
      backgroundColor: 'transparent',
      border: 'none',
      color: 'white',
      cursor: 'pointer',
      fontSize: '16px',
    },
    messagesContainer: {
      flex: 1,
      overflowY: 'auto' as const,
      padding: '16px',
      backgroundColor: '#f5f5f5',
      display: 'flex',
      flexDirection: 'column' as const,
    },
    messageRow: {
      display: 'flex',
      marginBottom: '16px',
    },
    userMessageRow: {
      justifyContent: 'flex-end',
    },
    assistantMessageRow: {
      justifyContent: 'flex-start',
    },
    avatar: {
      width: '28px',
      height: '28px',
      borderRadius: '50%',
      backgroundColor: '#e53e3e',
      display: 'flex',
      justifyContent: 'center',
      alignItems: 'center',
      color: 'white',
      fontSize: '12px',
      marginRight: '8px',
      alignSelf: 'flex-end',
    },
    userAvatar: {
      backgroundColor: '#c53030',
      marginLeft: '8px',
      marginRight: 0,
    },
    message: {
      padding: '12px',
      borderRadius: '12px',
      maxWidth: '80%',
      wordBreak: 'break-word' as const,
    },
    userMessage: {
      backgroundColor: '#e53e3e',
      color: 'white',
      borderBottomRightRadius: '0',
    },
    assistantMessage: {
      backgroundColor: 'white',
      color: 'black',
      borderBottomLeftRadius: '0',
    },
    messageContent: {
      margin: 0,
      fontSize: '14px',
      whiteSpace: 'pre-wrap' as const,
    },
    messageTime: {
      fontSize: '10px',
      marginTop: '4px',
      textAlign: 'right' as const,
      opacity: 0.7,
    },
    inputContainer: {
      display: 'flex',
      padding: '12px',
      borderTop: '1px solid #e2e8f0',
      backgroundColor: 'white',
    },
    input: {
      flex: 1,
      padding: '8px 12px',
      borderRadius: '4px',
      border: '1px solid #e2e8f0',
      marginRight: '8px',
    },
    sendButton: {
      padding: '0 12px',
      backgroundColor: '#e53e3e',
      color: 'white',
      border: 'none',
      borderRadius: '4px',
      cursor: 'pointer',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
    },
    loadingContainer: {
      display: 'flex',
      justifyContent: 'flex-start',
      marginBottom: '16px',
    },
    loadingBubble: {
      padding: '12px',
      backgroundColor: 'white',
      borderRadius: '12px',
      borderBottomLeftRadius: '0',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
    },
    loadingDots: {
      display: 'flex',
      gap: '4px',
    },
    loadingDot: {
      width: '6px',
      height: '6px',
      borderRadius: '50%',
      backgroundColor: '#e53e3e',
      animation: 'pulse 1.2s infinite',
    },
  };
  
  const chatIconSvg = (
    <svg width="24" height="24" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
      <path 
        d="M12 22C17.5228 22 22 17.5228 22 12C22 6.47715 17.5228 2 12 2C6.47715 2 2 6.47715 2 12C2 13.8214 2.48697 15.5291 3.33782 17L2.5 21.5L7 20.6622C8.47087 21.513 10.1786 22 12 22Z" 
        stroke="currentColor" 
        strokeWidth="2" 
        strokeLinecap="round" 
        strokeLinejoin="round"
      />
    </svg>
  );
  
  const closeIconSvg = (
    <svg width="14" height="14" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
      <path d="M18 6L6 18M6 6L18 18" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"/>
    </svg>
  );
  
  const sendIconSvg = (
    <svg width="16" height="16" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
      <path d="M22 2L11 13M22 2L15 22L11 13M22 2L2 9L11 13" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"/>
    </svg>
  );
  
  return (
    <>
      {/* Chat button */}
      <button 
        style={chatbotStyles.chatButton}
        onClick={handleToggle}
        aria-label="Open chat"
      >
        {chatIconSvg}
      </button>
      
      {/* Chat container */}
      <div style={chatbotStyles.chatContainer}>
        {/* Header */}
        <div style={chatbotStyles.chatHeader}>
          <div style={chatbotStyles.logoContainer}>
            <div style={chatbotStyles.logo}></div>
            <h3 style={chatbotStyles.title}>LifeLink Assistant</h3>
          </div>
          <button 
            style={chatbotStyles.closeButton}
            onClick={handleToggle}
            aria-label="Close chat"
          >
            {closeIconSvg}
          </button>
        </div>
        
        {/* Messages */}
        <div style={chatbotStyles.messagesContainer}>
          {messages.map((message, index) => (
            <div 
              key={index}
              style={{
                ...chatbotStyles.messageRow,
                ...(message.role === 'user' ? chatbotStyles.userMessageRow : chatbotStyles.assistantMessageRow)
              }}
            >
              {message.role === 'assistant' && (
                <div style={chatbotStyles.avatar}>
                  L
                </div>
              )}
              
              <div 
                style={{
                  ...chatbotStyles.message,
                  ...(message.role === 'user' ? chatbotStyles.userMessage : chatbotStyles.assistantMessage)
                }}
              >
                <p style={chatbotStyles.messageContent}>
                  {message.content}
                </p>
                <div 
                  style={{
                    ...chatbotStyles.messageTime,
                    textAlign: message.role === 'user' ? 'right' : 'left'
                  }}
                >
                  {message.timestamp?.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}
                </div>
              </div>
              
              {message.role === 'user' && (
                <div style={{...chatbotStyles.avatar, ...chatbotStyles.userAvatar}}>
                  U
                </div>
              )}
            </div>
          ))}
          
          {loading && (
            <div style={chatbotStyles.loadingContainer}>
              <div style={chatbotStyles.avatar}>
                L
              </div>
              <div style={chatbotStyles.loadingBubble}>
                <div style={chatbotStyles.loadingDots}>
                  <div style={{...chatbotStyles.loadingDot, animationDelay: '0s'}}></div>
                  <div style={{...chatbotStyles.loadingDot, animationDelay: '0.2s'}}></div>
                  <div style={{...chatbotStyles.loadingDot, animationDelay: '0.4s'}}></div>
                </div>
              </div>
            </div>
          )}
          
          <div ref={messagesEndRef}></div>
        </div>
        
        {/* Input */}
        <div style={chatbotStyles.inputContainer}>
          <input
            type="text"
            style={chatbotStyles.input}
            placeholder="Type your message here..."
            value={input}
            onChange={handleInputChange}
            onKeyDown={handleKeyPress}
            disabled={loading}
          />
          <button
            style={{
              ...chatbotStyles.sendButton,
              opacity: !input.trim() || loading ? 0.6 : 1,
              cursor: !input.trim() || loading ? 'not-allowed' : 'pointer'
            }}
            onClick={handleSend}
            disabled={!input.trim() || loading}
          >
            {sendIconSvg}
          </button>
        </div>
      </div>
    </>
  );
};

export default Chatbot; 